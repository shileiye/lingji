#ifndef LINGJI_AUDIO_CHANNEL_H_
#define LINGJI_AUDIO_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/event_channel.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <windows.h>
#include <mmsystem.h>

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

class AudioChannel {
 public:
  static void Register(flutter::BinaryMessenger* messenger, HWND window);
  ~AudioChannel();

 private:
  AudioChannel(flutter::BinaryMessenger* messenger, HWND window);

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  bool StartRecording(const std::wstring& path, bool append,
                      uint64_t initial_bytes, std::string* error);
  void StopRecording();
  void PauseRecording();
  void ResumeRecording();
  bool StartPlayback(const std::wstring& path, std::string* error);
  void StopPlaybackInternal();
  bool LoadWav(const std::wstring& path, std::string* error);
  void FillPlaybackBuffer();
  void EmitState();
  void PatchWavHeader();
  void PatchWavHeaderLive();
  static void WriteWavHeader(FILE* f, uint32_t data_bytes);

  static void CALLBACK WaveInProc(HWAVEIN hwi, UINT uMsg, DWORD_PTR dwInstance,
                                  DWORD_PTR dwParam1, DWORD_PTR dwParam2);
  static void CALLBACK WaveOutProc(HWAVEOUT hwo, UINT uMsg, DWORD_PTR dwInstance,
                                   DWORD_PTR dwParam1, DWORD_PTR dwParam2);

  HWND window_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> pcm_channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> state_channel_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> pcm_sink_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> state_sink_;

  // Recording
  HWAVEIN wave_in_ = nullptr;
  WAVEHDR in_headers_[3] = {};
  std::vector<uint8_t> in_buffers_[3];
  std::wstring record_path_;
  FILE* record_file_ = nullptr;
  uint64_t record_bytes_ = 0;
  bool recording_ = false;
  bool record_paused_ = false;
  DWORD last_header_tick_ = 0;

  // Playback
  HWAVEOUT wave_out_ = nullptr;
  WAVEHDR out_headers_[3] = {};
  std::vector<int16_t> out_buffers_[3];
  std::vector<int16_t> pcm_data_;
  double play_sample_pos_ = 0.0;
  double rate_ = 1.0;
  bool playing_ = false;
  bool paused_ = false;
  DWORD last_state_tick_ = 0;
};

#endif  // LINGJI_AUDIO_CHANNEL_H_
