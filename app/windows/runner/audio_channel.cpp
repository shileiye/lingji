#include "audio_channel.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <sstream>

namespace {

constexpr int kSampleRate = 16000;
constexpr int kFrameSamples = 640;  // 40 ms
constexpr int kFrameBytes = kFrameSamples * 2;
constexpr int kPlayChunkSamples = 3200;  // 200 ms

std::wstring ToWide(const std::string& s) {
  if (s.empty()) return L"";
  int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0);
  if (n <= 1) return L"";
  std::wstring w(static_cast<size_t>(n - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, &w[0], n);
  return w;
}

std::string ToUtf8(const std::wstring& w) {
  if (w.empty()) return "";
  int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (n <= 1) return "";
  std::string s(static_cast<size_t>(n - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, w.c_str(), -1, &s[0], n, nullptr, nullptr);
  return s;
}

}  // namespace

void AudioChannel::WriteWavHeader(FILE* f, uint32_t data_bytes) {
  uint8_t h[44] = {};
  memcpy(h, "RIFF", 4);
  uint32_t riff = 36 + data_bytes;
  memcpy(h + 4, &riff, 4);
  memcpy(h + 8, "WAVEfmt ", 8);
  uint32_t fmt = 16;
  uint16_t pcm = 1, ch = 1, bits = 16, block_align = 2;
  uint32_t rate = kSampleRate, byte_rate = kSampleRate * 2;
  memcpy(h + 16, &fmt, 4);
  memcpy(h + 20, &pcm, 2);
  memcpy(h + 22, &ch, 2);
  memcpy(h + 24, &rate, 4);
  memcpy(h + 28, &byte_rate, 4);
  memcpy(h + 32, &block_align, 2);
  memcpy(h + 34, &bits, 2);
  memcpy(h + 36, "data", 4);
  memcpy(h + 40, &data_bytes, 4);
  fseek(f, 0, SEEK_SET);
  fwrite(h, 1, 44, f);
  fflush(f);
}

void AudioChannel::Register(flutter::BinaryMessenger* messenger, HWND window) {
  // Lifetime is tied to the Flutter engine/window (process lifetime for desktop).
  new AudioChannel(messenger, window);
}

AudioChannel::AudioChannel(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  const auto& method_codec = flutter::StandardMethodCodec::GetInstance();
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "lingji/audio", &method_codec);
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) { HandleMethodCall(call, std::move(result)); });

  pcm_channel_ = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
      messenger, "lingji/audio/pcm", &method_codec);
  using SinkPtr = std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>;
  using ErrorPtr = std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>>;
  pcm_channel_->SetStreamHandler(
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*, SinkPtr&& events) -> ErrorPtr {
            pcm_sink_ = std::move(events);
            return nullptr;
          },
          [this](const flutter::EncodableValue*) -> ErrorPtr {
            pcm_sink_.reset();
            return nullptr;
          }));
  state_channel_ = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
      messenger, "lingji/audio/state", &method_codec);
  state_channel_->SetStreamHandler(
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue*, SinkPtr&& events) -> ErrorPtr {
            state_sink_ = std::move(events);
            return nullptr;
          },
          [this](const flutter::EncodableValue*) -> ErrorPtr {
            state_sink_.reset();
            return nullptr;
          }));
}

AudioChannel::~AudioChannel() {
  StopRecording();
  StopPlaybackInternal();
}

void AudioChannel::EmitState() {
  if (!state_sink_) return;
  flutter::EncodableMap m;
  m[flutter::EncodableValue("recording")] = flutter::EncodableValue(recording_);
  m[flutter::EncodableValue("recordPaused")] = flutter::EncodableValue(record_paused_);
  m[flutter::EncodableValue("playing")] = flutter::EncodableValue(playing_ && !paused_);
  m[flutter::EncodableValue("paused")] = flutter::EncodableValue(paused_);
  m[flutter::EncodableValue("rate")] = flutter::EncodableValue(rate_);
  // Only report playback position/duration when a WAV is actually loaded;
  // otherwise state ticks must never reset Dart's position or duration.
  if (!pcm_data_.empty()) {
    double duration = static_cast<double>(pcm_data_.size()) / kSampleRate;
    double position = play_sample_pos_ / kSampleRate;
    m[flutter::EncodableValue("position")] = flutter::EncodableValue(position);
    m[flutter::EncodableValue("duration")] = flutter::EncodableValue(duration);
  }
  state_sink_->Success(flutter::EncodableValue(std::move(m)));
}

void AudioChannel::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args = call.arguments();
  const auto* map = args ? std::get_if<flutter::EncodableMap>(args) : nullptr;
  auto str_arg = [map](const char* key, std::string* out) {
    if (!map) return false;
    auto it = map->find(flutter::EncodableValue(key));
    if (it == map->end()) return false;
    const auto* s = std::get_if<std::string>(&it->second);
    if (!s) return false;
    *out = *s;
    return true;
  };
  auto double_arg = [map](const char* key, double def) {
    if (!map) return def;
    auto it = map->find(flutter::EncodableValue(key));
    if (it == map->end()) return def;
    if (const auto* d = std::get_if<double>(&it->second)) return *d;
    if (const auto* i = std::get_if<int32_t>(&it->second)) return static_cast<double>(*i);
    if (const auto* l = std::get_if<int64_t>(&it->second)) return static_cast<double>(*l);
    return def;
  };
  auto bool_arg = [map](const char* key, bool def) {
    if (!map) return def;
    auto it = map->find(flutter::EncodableValue(key));
    if (it == map->end()) return def;
    if (const auto* b = std::get_if<bool>(&it->second)) return *b;
    return def;
  };
  auto int_arg = [map](const char* key, uint64_t def) {
    if (!map) return def;
    auto it = map->find(flutter::EncodableValue(key));
    if (it == map->end()) return def;
    if (const auto* i = std::get_if<int32_t>(&it->second)) return static_cast<uint64_t>(*i);
    if (const auto* l = std::get_if<int64_t>(&it->second)) return static_cast<uint64_t>(*l);
    return def;
  };

  const std::string& name = call.method_name();
  if (name == "startRecording") {
    std::string path;
    if (!str_arg("path", &path)) return result->Error("ARG", "missing path");
    const bool append = bool_arg("append", false);
    const uint64_t initial_bytes = int_arg("initialBytes", 0);
    std::string err;
    if (!StartRecording(ToWide(path), append, initial_bytes, &err)) {
      return result->Error("RECORD", err);
    }
    return result->Success(flutter::EncodableValue(ToUtf8(record_path_)));
  }
  if (name == "stopRecording") {
    StopRecording();
    double dur = static_cast<double>(record_bytes_ / 2) / kSampleRate;
    return result->Success(flutter::EncodableValue(dur));
  }
  if (name == "pauseRecording") {
    PauseRecording();
    return result->Success();
  }
  if (name == "resumeRecording") {
    ResumeRecording();
    return result->Success();
  }
  if (name == "startPlayback") {
    std::string path;
    if (!str_arg("path", &path)) return result->Error("ARG", "missing path");
    std::string err;
    if (!StartPlayback(ToWide(path), &err)) return result->Error("PLAY", err);
    return result->Success();
  }
  if (name == "pausePlayback") {
    if (wave_out_) waveOutPause(wave_out_);
    paused_ = true;
    EmitState();
    return result->Success();
  }
  if (name == "resumePlayback") {
    if (wave_out_) waveOutRestart(wave_out_);
    paused_ = false;
    EmitState();
    return result->Success();
  }
  if (name == "stopPlayback") {
    StopPlaybackInternal();
    EmitState();
    return result->Success();
  }
  if (name == "seek") {
    double pos = double_arg("seconds", 0.0);
    if (wave_out_) {
      waveOutReset(wave_out_);
      for (int i = 0; i < 3; ++i) memset(&out_headers_[i], 0, sizeof(WAVEHDR));
    }
    play_sample_pos_ = std::clamp(pos * kSampleRate, 0.0, static_cast<double>(pcm_data_.size()));
    playing_ = !pcm_data_.empty() && wave_out_ != nullptr;
    paused_ = false;
    if (playing_) FillPlaybackBuffer();
    EmitState();
    return result->Success();
  }
  if (name == "setRate") {
    rate_ = std::clamp(double_arg("rate", 1.0), 0.5, 3.0);
    EmitState();
    return result->Success();
  }
  if (name == "pickAudioFile") {
    wchar_t buf[4096] = {};
    OPENFILENAMEW of = {};
    of.lStructSize = sizeof(of);
    of.hwndOwner = window_;
    of.lpstrFilter = L"音频文件\0*.mp3;*.wav;*.m4a;*.aac;*.flac;*.ogg\0所有文件\0*.*\0";
    of.lpstrFile = buf;
    of.nMaxFile = 4096;
    of.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST;
    if (GetOpenFileNameW(&of)) return result->Success(flutter::EncodableValue(ToUtf8(buf)));
    return result->Success();
  }
  if (name == "saveFile" || name == "saveFileFromPath") {
    std::string suggested;
    str_arg("suggestedName", &suggested);
    std::string source_path;
    std::vector<uint8_t> bytes;
    if (name == "saveFileFromPath") {
      if (!str_arg("sourcePath", &source_path) || source_path.empty()) {
        return result->Error("ARG", "missing sourcePath");
      }
    } else {
      if (map) {
        auto it = map->find(flutter::EncodableValue("data"));
        if (it != map->end()) {
          if (const auto* typed = std::get_if<std::vector<uint8_t>>(&it->second)) {
            bytes = *typed;
          } else if (const auto* list = std::get_if<flutter::EncodableList>(&it->second)) {
            bytes.reserve(list->size());
            for (const auto& v : *list) {
              if (const auto* i = std::get_if<int32_t>(&v)) {
                bytes.push_back(static_cast<uint8_t>(*i));
              } else if (const auto* l = std::get_if<int64_t>(&v)) {
                bytes.push_back(static_cast<uint8_t>(*l));
              }
            }
          }
        }
      }
      if (bytes.empty()) return result->Error("ARG", "missing data");
    }
    wchar_t buf[4096] = {};
    auto wide = ToWide(suggested);
    wcsncpy_s(buf, wide.c_str(), 4095);
    OPENFILENAMEW of = {};
    of.lStructSize = sizeof(of);
    of.hwndOwner = window_;
    of.lpstrFile = buf;
    of.nMaxFile = 4096;
    of.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST;
    if (GetSaveFileNameW(&of)) {
      if (!source_path.empty()) {
        FILE* in = _wfopen(ToWide(source_path).c_str(), L"rb");
        if (!in) return result->Error("IO", "cannot read export file");
        FILE* out = _wfopen(buf, L"wb");
        if (!out) {
          fclose(in);
          return result->Error("IO", "cannot write file");
        }
        std::vector<uint8_t> chunk(65536);
        size_t n = 0;
        while ((n = fread(chunk.data(), 1, chunk.size(), in)) > 0) {
          if (fwrite(chunk.data(), 1, n, out) != n) {
            fclose(in);
            fclose(out);
            return result->Error("IO", "cannot write file");
          }
        }
        fclose(in);
        fclose(out);
        return result->Success(flutter::EncodableValue(ToUtf8(buf)));
      }
      FILE* f = _wfopen(buf, L"wb");
      if (!f) return result->Error("IO", "cannot write file");
      fwrite(bytes.data(), 1, bytes.size(), f);
      fclose(f);
      return result->Success(flutter::EncodableValue(ToUtf8(buf)));
    }
    return result->Success();
  }
  return result->NotImplemented();
}

bool AudioChannel::StartRecording(const std::wstring& path, bool append,
                                  uint64_t initial_bytes, std::string* error) {
  StopRecording();
  StopPlaybackInternal();
  record_path_ = path;
  record_file_ = _wfopen(path.c_str(), append ? L"r+b" : L"wb");
  if (!record_file_) {
    *error = "cannot open WAV file for writing";
    return false;
  }
  if (append) {
    uint8_t hdr[44];
    if (fread(hdr, 1, 44, record_file_) != 44 ||
        memcmp(hdr, "RIFF", 4) != 0 || memcmp(hdr + 8, "WAVE", 4) != 0 ||
        memcmp(hdr + 36, "data", 4) != 0) {
      fclose(record_file_);
      record_file_ = nullptr;
      *error = "cannot append: invalid existing WAV header";
      return false;
    }
    uint32_t ch = hdr[22] | (hdr[23] << 8);
    uint32_t rate = hdr[24] | (hdr[25] << 8) | (hdr[26] << 16) | (hdr[27] << 24);
    uint32_t bits = hdr[34] | (hdr[35] << 8);
    if (ch != 1 || bits != 16 || rate != kSampleRate) {
      fclose(record_file_);
      record_file_ = nullptr;
      *error = "cannot append: WAV must be 16 kHz mono PCM16";
      return false;
    }
    // Prefer the real file size over a possibly stale header (e.g. after power loss).
    fseek(record_file_, 0, SEEK_END);
    long file_len = ftell(record_file_);
    uint64_t file_bytes = file_len > 44 ? static_cast<uint64_t>(file_len - 44) : 0;
    record_bytes_ = std::min<uint64_t>(std::max<uint64_t>(initial_bytes, file_bytes), 0xFFFFFFFFu);
    file_bytes = record_bytes_ - (record_bytes_ % 2);
    WriteWavHeader(record_file_, static_cast<uint32_t>(file_bytes));
    fseek(record_file_, 0, SEEK_END);
  } else {
    WriteWavHeader(record_file_, 0);
    record_bytes_ = 0;
  }
  record_paused_ = false;

  WAVEFORMATEX fmt = {};
  fmt.wFormatTag = WAVE_FORMAT_PCM;
  fmt.nChannels = 1;
  fmt.nSamplesPerSec = kSampleRate;
  fmt.wBitsPerSample = 16;
  fmt.nBlockAlign = 2;
  fmt.nAvgBytesPerSec = kSampleRate * 2;
  fmt.cbSize = 0;

  MMRESULT rc = waveInOpen(&wave_in_, WAVE_MAPPER, &fmt,
                           reinterpret_cast<DWORD_PTR>(&AudioChannel::WaveInProc),
                           reinterpret_cast<DWORD_PTR>(this), CALLBACK_FUNCTION);
  if (rc != MMSYSERR_NOERROR) {
    fclose(record_file_);
    record_file_ = nullptr;
    *error = "waveInOpen failed: " + std::to_string(rc);
    return false;
  }
  for (int i = 0; i < 3; ++i) {
    in_buffers_[i].assign(kFrameBytes, 0);
    memset(&in_headers_[i], 0, sizeof(WAVEHDR));
    in_headers_[i].lpData = reinterpret_cast<LPSTR>(in_buffers_[i].data());
    in_headers_[i].dwBufferLength = kFrameBytes;
    in_headers_[i].dwUser = static_cast<DWORD_PTR>(i);
    waveInPrepareHeader(wave_in_, &in_headers_[i], sizeof(WAVEHDR));
    waveInAddBuffer(wave_in_, &in_headers_[i], sizeof(WAVEHDR));
  }
  recording_ = true;
  waveInStart(wave_in_);
  EmitState();
  return true;
}

void AudioChannel::PatchWavHeaderLive() {
  if (!record_file_) return;
  long pos = ftell(record_file_);
  uint32_t data_bytes = static_cast<uint32_t>(std::min<uint64_t>(record_bytes_, 0xFFFFFFFFu));
  uint32_t riff = 36 + data_bytes;
  fseek(record_file_, 4, SEEK_SET);
  fwrite(&riff, 1, 4, record_file_);
  fseek(record_file_, 40, SEEK_SET);
  fwrite(&data_bytes, 1, 4, record_file_);
  fflush(record_file_);
  if (pos >= 0) fseek(record_file_, pos, SEEK_SET);
}

void AudioChannel::PatchWavHeader() {
  if (!record_file_) return;
  WriteWavHeader(record_file_, static_cast<uint32_t>(std::min<uint64_t>(record_bytes_, 0xFFFFFFFFu)));
  fclose(record_file_);
  record_file_ = nullptr;
}

void AudioChannel::PauseRecording() {
  if (!recording_ || record_paused_ || !wave_in_) return;
  record_paused_ = true;
  waveInStop(wave_in_);
  EmitState();
}

void AudioChannel::ResumeRecording() {
  if (!recording_ || !record_paused_ || !wave_in_) return;
  record_paused_ = false;
  waveInStart(wave_in_);
  EmitState();
}

void AudioChannel::StopRecording() {
  if (!recording_ && !wave_in_) return;
  recording_ = false;
  record_paused_ = false;
  if (wave_in_) {
    waveInStop(wave_in_);
    waveInReset(wave_in_);
    for (int i = 0; i < 3; ++i) {
      waveInUnprepareHeader(wave_in_, &in_headers_[i], sizeof(WAVEHDR));
    }
    waveInClose(wave_in_);
    wave_in_ = nullptr;
  }
  PatchWavHeader();
  EmitState();
}

void CALLBACK AudioChannel::WaveInProc(HWAVEIN, UINT uMsg, DWORD_PTR dwInstance,
                                       DWORD_PTR dwParam1, DWORD_PTR) {
  if (uMsg != WIM_DATA) return;
  auto* self = reinterpret_cast<AudioChannel*>(dwInstance);
  auto* hdr = reinterpret_cast<WAVEHDR*>(dwParam1);
  if (!self->recording_ || !self->wave_in_ || !self->record_file_) return;
  DWORD n = hdr->dwBytesRecorded ? hdr->dwBytesRecorded : hdr->dwBufferLength;
  if (!self->record_paused_) {
    fwrite(hdr->lpData, 1, n, self->record_file_);
    self->record_bytes_ += n;
    DWORD now_header = GetTickCount();
    if (now_header - self->last_header_tick_ > 1500) {
      self->last_header_tick_ = now_header;
      self->PatchWavHeaderLive();
    }
  }

  if (self->pcm_sink_ && !self->record_paused_) {
    std::vector<uint8_t> chunk(hdr->lpData, hdr->lpData + n);
    self->pcm_sink_->Success(flutter::EncodableValue(std::move(chunk)));
  }
  DWORD now = GetTickCount();
  if (!self->record_paused_ && now - self->last_state_tick_ > 150) {
    self->last_state_tick_ = now;
    double level = 0.0;
    const auto* s = reinterpret_cast<const int16_t*>(hdr->lpData);
    const int count = static_cast<int>(n / 2);
    for (int i = 0; i < count; ++i) {
      double v = std::abs(static_cast<double>(s[i])) / 32768.0;
      if (v > level) level = v;
    }
    if (self->state_sink_) {
      flutter::EncodableMap m;
      m[flutter::EncodableValue("level")] = flutter::EncodableValue(level);
      self->state_sink_->Success(flutter::EncodableValue(std::move(m)));
    }
  }
  waveInAddBuffer(self->wave_in_, hdr, sizeof(WAVEHDR));
}

bool AudioChannel::LoadWav(const std::wstring& path, std::string* error) {
  FILE* f = _wfopen(path.c_str(), L"rb");
  if (!f) {
    *error = "cannot open audio file";
    return false;
  }
  uint8_t hdr[44];
  if (fread(hdr, 1, 44, f) != 44 || memcmp(hdr, "RIFF", 4) != 0 || memcmp(hdr + 8, "WAVE", 4) != 0) {
    fclose(f);
    *error = "not a WAV file (decode first)";
    return false;
  }
  uint16_t ch = hdr[22] | (hdr[23] << 8);
  uint32_t rate = hdr[24] | (hdr[25] << 8) | (hdr[26] << 16) | (hdr[27] << 24);
  uint16_t bits = hdr[34] | (hdr[35] << 8);
  uint32_t data_len = hdr[40] | (hdr[41] << 8) | (hdr[42] << 16) | (hdr[43] << 24);
  if (ch != 1 || bits != 16 || rate != kSampleRate) {
    fclose(f);
    *error = "WAV must be 16 kHz mono PCM16";
    return false;
  }
  pcm_data_.resize(data_len / 2);
  if (fread(pcm_data_.data(), 2, pcm_data_.size(), f) != pcm_data_.size()) {
    fclose(f);
    *error = "truncated WAV data";
    return false;
  }
  fclose(f);
  return true;
}

void AudioChannel::FillPlaybackBuffer() {
  if (!wave_out_) return;
  for (int i = 0; i < 3; ++i) {
    if (!(out_headers_[i].dwFlags & WHDR_INQUEUE) && out_buffers_[i].size() == kPlayChunkSamples) {
      int16_t* dst = out_buffers_[i].data();
      for (int j = 0; j < kPlayChunkSamples; ++j) {
        double pos = play_sample_pos_ + j * rate_;
        size_t idx = static_cast<size_t>(pos);
        if (idx + 1 >= pcm_data_.size()) {
          dst[j] = idx < pcm_data_.size() ? pcm_data_[idx] : 0;
        } else {
          double frac = pos - idx;
          dst[j] = static_cast<int16_t>(pcm_data_[idx] * (1.0 - frac) + pcm_data_[idx + 1] * frac);
        }
      }
      play_sample_pos_ += kPlayChunkSamples * rate_;
      if (play_sample_pos_ >= pcm_data_.size()) {
        play_sample_pos_ = static_cast<double>(pcm_data_.size());
      }
      memset(&out_headers_[i], 0, sizeof(WAVEHDR));
      out_headers_[i].lpData = reinterpret_cast<LPSTR>(dst);
      out_headers_[i].dwBufferLength = kPlayChunkSamples * 2;
      out_headers_[i].dwUser = static_cast<DWORD_PTR>(i);
      waveOutPrepareHeader(wave_out_, &out_headers_[i], sizeof(WAVEHDR));
      waveOutWrite(wave_out_, &out_headers_[i], sizeof(WAVEHDR));
    }
  }
}

bool AudioChannel::StartPlayback(const std::wstring& path, std::string* error) {
  StopPlaybackInternal();
  if (!LoadWav(path, error)) return false;
  play_sample_pos_ = 0;
  paused_ = false;
  WAVEFORMATEX fmt = {};
  fmt.wFormatTag = WAVE_FORMAT_PCM;
  fmt.nChannels = 1;
  fmt.nSamplesPerSec = kSampleRate;
  fmt.wBitsPerSample = 16;
  fmt.nBlockAlign = 2;
  fmt.nAvgBytesPerSec = kSampleRate * 2;
  MMRESULT rc = waveOutOpen(&wave_out_, WAVE_MAPPER, &fmt,
                            reinterpret_cast<DWORD_PTR>(&AudioChannel::WaveOutProc),
                            reinterpret_cast<DWORD_PTR>(this), CALLBACK_FUNCTION);
  if (rc != MMSYSERR_NOERROR) {
    *error = "waveOutOpen failed: " + std::to_string(rc);
    return false;
  }
  for (int i = 0; i < 3; ++i) out_buffers_[i].assign(kPlayChunkSamples, 0);
  playing_ = true;
  FillPlaybackBuffer();
  EmitState();
  return true;
}

void CALLBACK AudioChannel::WaveOutProc(HWAVEOUT, UINT uMsg, DWORD_PTR dwInstance,
                                        DWORD_PTR dwParam1, DWORD_PTR) {
  if (uMsg != WOM_DONE) return;
  auto* self = reinterpret_cast<AudioChannel*>(dwInstance);
  auto* hdr = reinterpret_cast<WAVEHDR*>(dwParam1);
  waveOutUnprepareHeader(self->wave_out_, hdr, sizeof(WAVEHDR));
  hdr->dwFlags = 0;
  if (self->playing_ && !self->paused_) {
    self->FillPlaybackBuffer();
  }
  DWORD now = GetTickCount();
  if (now - self->last_state_tick_ > 100) {
    self->last_state_tick_ = now;
    self->EmitState();
  }
}

void AudioChannel::StopPlaybackInternal() {
  playing_ = false;
  paused_ = false;
  if (wave_out_) {
    waveOutReset(wave_out_);
    for (int i = 0; i < 3; ++i) {
      waveOutUnprepareHeader(wave_out_, &out_headers_[i], sizeof(WAVEHDR));
      memset(&out_headers_[i], 0, sizeof(WAVEHDR));
    }
    waveOutClose(wave_out_);
    wave_out_ = nullptr;
  }
}
