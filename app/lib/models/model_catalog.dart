/// Catalog of tinyasr INT4 speech models (mirrors github.com/dkaraush/tinyasr/models).
///
/// The Chinese model is bundled with the app; every other model is downloaded on demand,
/// cached in local app storage and hot-loaded into the native engine without restarting.
class ModelInfo {
  const ModelInfo({
    required this.id,
    required this.name,
    required this.nameEn,
    required this.langs,
    required this.mb,
    this.bundled = false,
    this.featured = false,
  });

  /// File stem, e.g. `zh` → `zh.tzf` / `zh.tzf.gz`.
  final String id;
  final String name;
  final String nameEn;
  final List<String> langs;
  final double mb;
  final bool bundled;
  final bool featured;

  String get file => '$id.tzf';
  String get gzFile => '$id.tzf.gz';
  String get badge {
    if (id == 'zh') return '中';
    final code = langs.first.split('-').first.toUpperCase();
    return code.length > 2 ? code.substring(0, 2) : code;
  }

  Map<String, dynamic> toCatalogJson() => {
    'id': id,
    'file': file,
    'name': name,
    'langs': langs,
    'mb': mb,
    'bundled': bundled,
  };
}

const List<ModelInfo> kModelCatalog = [
  ModelInfo(
    id: 'zh',
    name: '中文（简体 / 繁体）',
    nameEn: 'Chinese (Simplified, Traditional)',
    langs: ['zh-Hans', 'zh-Hant'],
    mb: 37.2,
    bundled: true,
    featured: true,
  ),
  ModelInfo(
    id: 'en-ru-uk',
    name: '英语 · 俄语 · 乌克兰语',
    nameEn: 'English, Russian, Ukrainian',
    langs: ['en', 'ru', 'uk'],
    mb: 33.4,
    featured: true,
  ),
  ModelInfo(
    id: 'en-es-it-pt',
    name: '西班牙语 · 意大利语 · 葡萄牙语',
    nameEn: 'Spanish, Italian, Portuguese',
    langs: ['es', 'it', 'pt'],
    mb: 32.2,
    featured: true,
  ),
  ModelInfo(
    id: 'ja',
    name: '日语（标准 / 平假名 / 片假名）',
    nameEn: 'Japanese (Standard, Hiragana, Katakana)',
    langs: ['ja', 'ja-Hira', 'ja-Kana'],
    mb: 37.0,
    featured: true,
  ),
  ModelInfo(
    id: 'ko',
    name: '韩语',
    nameEn: 'Korean',
    langs: ['ko'],
    mb: 36.0,
    featured: true,
  ),
  ModelInfo(
    id: 'fr-de',
    name: '法语 · 德语',
    nameEn: 'French, German',
    langs: ['fr', 'de'],
    mb: 32.3,
    featured: true,
  ),
  ModelInfo(
    id: 'ar',
    name: '阿拉伯语（标准语 + 11 种方言）',
    nameEn: 'Arabic (standard + 11 dialects)',
    langs: [
      'ar',
      'ar-EG',
      'ar-Levantine',
      'ar-Gulf',
      'ar-IQ',
      'ar-MA',
      'ar-DZ',
      'ar-TN',
      'ar-LY',
      'ar-SD',
      'ar-YE',
      'ar-MR',
    ],
    mb: 31.3,
  ),
  ModelInfo(
    id: 'yue',
    name: '粤语（香港口语 / 书面语）',
    nameEn: 'Cantonese',
    langs: ['yue'],
    mb: 37.9,
  ),
  ModelInfo(
    id: 'vi',
    name: '越南语',
    nameEn: 'Vietnamese',
    langs: ['vi'],
    mb: 35.1,
  ),
  ModelInfo(
    id: 'th-lo',
    name: '泰语 · 老挝语',
    nameEn: 'Thai, Lao',
    langs: ['th', 'lo'],
    mb: 35.1,
  ),
  ModelInfo(
    id: 'id-ms',
    name: '印度尼西亚语 · 马来语',
    nameEn: 'Indonesian, Malay',
    langs: ['id', 'ms'],
    mb: 31.3,
  ),
  ModelInfo(
    id: 'hi-mr-ur',
    name: '印地语 · 马拉地语 · 乌尔都语',
    nameEn: 'Hindi, Marathi, Urdu',
    langs: ['hi', 'hi-Deva', 'mr', 'mr-Deva', 'ur'],
    mb: 31.8,
  ),
  ModelInfo(
    id: 'tr-az',
    name: '土耳其语 · 阿塞拜疆语',
    nameEn: 'Turkish, Azerbaijani',
    langs: ['tr', 'az'],
    mb: 31.3,
  ),
  ModelInfo(
    id: 'pl-cs-sk',
    name: '波兰语 · 捷克语 · 斯洛伐克语',
    nameEn: 'Polish, Czech, Slovak',
    langs: ['pl', 'cs', 'sk'],
    mb: 31.8,
  ),
  ModelInfo(
    id: 'nl-sv-no-da-is-af',
    name: '荷兰语 · 瑞典语 · 挪威语 · 丹麦语 · 冰岛语 · 南非荷兰语',
    nameEn: 'Dutch, Swedish, Norwegian, Danish, Icelandic, Afrikaans',
    langs: ['nl', 'sv', 'no-Bokmål', 'no-Nynorsk', 'da', 'is', 'af'],
    mb: 36.5,
  ),
  ModelInfo(
    id: 'bg-sr-hr-bs-sl-mk',
    name: '保加利亚语 · 塞尔维亚语 · 克罗地亚语 · 波斯尼亚语 · 斯洛文尼亚语 · 马其顿语',
    nameEn: 'Bulgarian, Serbian, Croatian, Bosnian, Slovenian, Macedonian',
    langs: ['bg', 'sr', 'sr_latn', 'hr', 'bs', 'sl', 'mk'],
    mb: 35.8,
  ),
  ModelInfo(
    id: 'ro-sq',
    name: '罗马尼亚语 · 阿尔巴尼亚语',
    nameEn: 'Romanian, Albanian',
    langs: ['ro', 'sq'],
    mb: 35.1,
  ),
  ModelInfo(id: 'el', name: '希腊语', nameEn: 'Greek', langs: ['el'], mb: 34.2),
  ModelInfo(
    id: 'hu-fi-et',
    name: '匈牙利语 · 芬兰语 · 爱沙尼亚语',
    nameEn: 'Hungarian, Finnish, Estonian',
    langs: ['hu', 'fi', 'et'],
    mb: 36.2,
  ),
  ModelInfo(id: 'he', name: '希伯来语', nameEn: 'Hebrew', langs: ['he'], mb: 36.1),
  ModelInfo(id: 'fa', name: '波斯语', nameEn: 'Persian', langs: ['fa'], mb: 35.8),
  ModelInfo(
    id: 'en-fa',
    name: '英语 · 波斯语',
    nameEn: 'English, Persian',
    langs: ['en', 'fa'],
    mb: 30.1,
  ),
  ModelInfo(
    id: 'uz',
    name: '乌兹别克语（拉丁 / 西里尔）',
    nameEn: 'Uzbek',
    langs: ['uz-Latn', 'uz-Latin-Russian', 'uz-Cyrl'],
    mb: 34.2,
  ),
  ModelInfo(
    id: 'kk-ky',
    name: '哈萨克语 · 吉尔吉斯语',
    nameEn: 'Kazakh, Kyrgyz',
    langs: ['kk', 'ky'],
    mb: 36.0,
  ),
  ModelInfo(
    id: 'ka-hy',
    name: '格鲁吉亚语 · 亚美尼亚语',
    nameEn: 'Georgian, Armenian',
    langs: ['ka', 'hy'],
    mb: 35.1,
  ),
  ModelInfo(
    id: 'ta-te-kn-ml',
    name: '泰米尔语 · 泰卢固语 · 卡纳达语 · 马拉雅拉姆语',
    nameEn: 'Tamil, Telugu, Kannada, Malayalam',
    langs: ['ta', 'te', 'kn', 'ml'],
    mb: 37.0,
  ),
  ModelInfo(
    id: 'gu-bn-pa-si-or-as',
    name: '古吉拉特语 · 孟加拉语 · 旁遮普语 · 僧伽罗语 · 奥里亚语 · 阿萨姆语',
    nameEn: 'Gujarati, Bengali, Punjabi, Sinhala, Odia, Assamese',
    langs: ['gu', 'bn', 'pa', 'si', 'or', 'as'],
    mb: 36.5,
  ),
  ModelInfo(id: 'bn', name: '孟加拉语', nameEn: 'Bengali', langs: ['bn'], mb: 34.2),
  ModelInfo(
    id: 'lt-lv',
    name: '立陶宛语 · 拉脱维亚语',
    nameEn: 'Lithuanian, Latvian',
    langs: ['lt', 'lv'],
    mb: 35.1,
  ),
  ModelInfo(
    id: 'ku',
    name: '库尔德语（库尔曼吉 / 索拉尼）',
    nameEn: 'Kurdish (Kurmanji, Sorani)',
    langs: ['ku-Kurmanji', 'ku-Sorani'],
    mb: 35.1,
  ),
  ModelInfo(
    id: 'tt-ba',
    name: '鞑靼语 · 巴什基尔语',
    nameEn: 'Tatar, Bashkir',
    langs: ['tt', 'ba'],
    mb: 36.0,
  ),
  ModelInfo(
    id: 'mn',
    name: '蒙古语',
    nameEn: 'Mongolian',
    langs: ['mn'],
    mb: 35.0,
  ),
  ModelInfo(id: 'tg', name: '塔吉克语', nameEn: 'Tajik', langs: ['tg'], mb: 35.0),
  ModelInfo(id: 'tk', name: '土库曼语', nameEn: 'Turkmen', langs: ['tk'], mb: 35.0),
  ModelInfo(
    id: 'am',
    name: '阿姆哈拉语',
    nameEn: 'Amharic',
    langs: ['am'],
    mb: 35.0,
  ),
  ModelInfo(
    id: 'be',
    name: '白俄罗斯语',
    nameEn: 'Belarusian',
    langs: ['be'],
    mb: 35.1,
  ),
  ModelInfo(
    id: 'en-km',
    name: '高棉语（含英语）',
    nameEn: 'Khmer',
    langs: ['km'],
    mb: 30.1,
  ),
  ModelInfo(id: 'my', name: '缅甸语', nameEn: 'Burmese', langs: ['my'], mb: 34.2),
];

final Map<String, ModelInfo> kModelsById = {
  for (final m in kModelCatalog) m.id: m,
};

ModelInfo? modelByFile(String file) {
  final id = file.endsWith('.tzf') ? file.substring(0, file.length - 4) : file;
  return kModelsById[id];
}

/// Base language code → model that recognizes it. Catalog order matters: `en` resolves to
/// `en-ru-uk` (first), never to `en-fa`.
final Map<String, ModelInfo> kModelForLanguage = () {
  final map = <String, ModelInfo>{};
  for (final m in kModelCatalog) {
    for (final l in m.langs) {
      map.putIfAbsent(baseLang(l), () => m);
    }
  }
  return map;
}();

String baseLang(String code) => code.split('-').first.toLowerCase();

const Map<String, String> _kLangAliases = {
  'nn': 'no-Nynorsk',
  'kmr': 'ku-Kurmanji',
  'ckb': 'ku-Sorani',
};

/// Resolves a language code (possibly a base code from tinylid) into a code the model accepts.
String resolveModelLang(
  ModelInfo? model,
  String lang, {
  Map<String, String> prefs = const {},
}) {
  if (model == null) return lang;
  final mapped = _kLangAliases[lang] ?? lang;
  if (model.langs.contains(mapped)) return mapped;
  final b = baseLang(mapped);
  final variants = model.langs.where((l) => baseLang(l) == b).toList();
  if (variants.isEmpty) return mapped;
  final pref = prefs[b];
  if (pref != null && variants.contains(pref)) return pref;
  return variants.first;
}

/// Chinese display name for a language code.
const Map<String, String> _kLangZh = {
  'en': '英语',
  'ru': '俄语',
  'uk': '乌克兰语',
  'es': '西班牙语',
  'it': '意大利语',
  'pt': '葡萄牙语',
  'uz': '乌兹别克语',
  'fa': '波斯语',
  'km': '高棉语',
  'ar': '阿拉伯语',
  'id': '印尼语',
  'ms': '马来语',
  'fr': '法语',
  'de': '德语',
  'zh': '中文',
  'tr': '土耳其语',
  'az': '阿塞拜疆语',
  'hi': '印地语',
  'mr': '马拉地语',
  'ur': '乌尔都语',
  'pl': '波兰语',
  'cs': '捷克语',
  'sk': '斯洛伐克语',
  'bg': '保加利亚语',
  'sr': '塞尔维亚语',
  'sr_latn': '塞尔维亚语',
  'hr': '克罗地亚语',
  'bs': '波斯尼亚语',
  'sl': '斯洛文尼亚语',
  'mk': '马其顿语',
  'gu': '古吉拉特语',
  'bn': '孟加拉语',
  'pa': '旁遮普语',
  'si': '僧伽罗语',
  'or': '奥里亚语',
  'as': '阿萨姆语',
  'ta': '泰米尔语',
  'te': '泰卢固语',
  'kn': '卡纳达语',
  'ml': '马拉雅拉姆语',
  'hu': '匈牙利语',
  'fi': '芬兰语',
  'et': '爱沙尼亚语',
  'ro': '罗马尼亚语',
  'sq': '阿尔巴尼亚语',
  'el': '希腊语',
  'ka': '格鲁吉亚语',
  'hy': '亚美尼亚语',
  'yue': '粤语',
  'lt': '立陶宛语',
  'lv': '拉脱维亚语',
  'ku': '库尔德语',
  'tt': '鞑靼语',
  'ba': '巴什基尔语',
  'mn': '蒙古语',
  'tg': '塔吉克语',
  'tk': '土库曼语',
  'am': '阿姆哈拉语',
  'be': '白俄罗斯语',
  'no': '挪威语',
  'nn': '新挪威语',
  'other': '其他语言',
  'nospeech': '无语音',
};

const Map<String, String> _kVariantZh = {
  'Hans': '简体',
  'Hant': '繁体',
  'Hira': '平假名',
  'Kana': '片假名',
  'Cyrl': '西里尔字母',
  'Latn': '拉丁字母',
  'Latin-Russian': '拉丁 · 俄语混合',
  'Deva': '天城文',
  'EG': '埃及',
  'Levantine': '黎凡特',
  'Gulf': '海湾',
  'IQ': '伊拉克',
  'MA': '摩洛哥',
  'DZ': '阿尔及利亚',
  'TN': '突尼斯',
  'LY': '利比亚',
  'SD': '苏丹',
  'YE': '也门',
  'MR': '毛里塔尼亚',
  'Bokmål': '书面挪威语',
  'Nynorsk': '新挪威语',
  'Kurmanji': '库尔曼吉',
  'Sorani': '索拉尼',
};

/// e.g. `zh-Hans` → `中文（简体）`, `en` → `英语`, `ar-EG` → `阿拉伯语（埃及）`.
String langDisplay(String? code, {bool withNative = false}) {
  if (code == null || code.isEmpty) return '未知语言';
  final parts = code.split('-');
  final b = parts.first.toLowerCase();
  final name = _kLangZh[b] ?? code;
  if (parts.length == 1) return name;
  final variants = parts
      .skip(1)
      .map((p) {
        return _kVariantZh[p] ?? _kVariantZh[p.toLowerCase()] ?? p;
      })
      .join(' · ');
  return '$name（$variants）';
}

/// Short language code for chips, e.g. `中文` / `英语` / `日语`.
String langShort(String? code) => langDisplay(code);

String formatDuration(double seconds, {bool hours = false}) {
  final total = seconds.isFinite && seconds > 0 ? seconds.round() : 0;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  if (h > 0 || hours) return '${h.toString().padLeft(2, '0')}:$mm:$ss';
  return '$mm:$ss';
}

String formatMb(double? bytesOrMb, {bool bytes = false}) {
  if (bytesOrMb == null || !bytesOrMb.isFinite) return '—';
  final mb = bytes ? bytesOrMb / 1e6 : bytesOrMb;
  return '${mb.toStringAsFixed(1)} MB';
}
