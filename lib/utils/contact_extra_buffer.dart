import 'dart:convert';
import 'dart:typed_data';

/// 微信 4.x contact.extra_buffer 的 Protobuf 精简解析结果。
/// 实测字段口径：
/// - field 2 (varint): 性别（1=男，2=女）
/// - field 4 (bytes): 个性签名
/// - field 5 (bytes): 国家代码（如 CN）
/// - field 6 (bytes): 省/州英文名（如 Heilongjiang）
/// - field 7 (bytes): 城市英文名（如 Harbin）
/// - field 30 (bytes): 逗号分隔的标签 ID（如 "2,6" 或 ",13,"），对应 contact_label.label_id_
class ContactExtraMeta {
  const ContactExtraMeta({
    this.genderCode = 0,
    this.signature = '',
    this.country = '',
    this.province = '',
    this.city = '',
    this.labelIds = const [],
    this.wechatTags = const [],
  });

  final int genderCode;
  final String signature;
  final String country;
  final String province;
  final String city;
  final List<int> labelIds;
  final List<String> wechatTags;

  String get genderText {
    switch (genderCode) {
      case 1:
        return '男';
      case 2:
        return '女';
      default:
        return '';
    }
  }

  String get regionText {
    final p = provinceNameZh(province);
    final c = cityNameZh(city);
    final parts = <String>[];
    if (p.isNotEmpty) parts.add(p);
    if (c.isNotEmpty && c != p) parts.add(c);
    if (parts.isEmpty) {
      if (country.isEmpty || country.toUpperCase() == 'CN') return '';
      return countryNameZh(country);
    }
    // 非中国大陆省份但填了国家时，仅在国外地区补国家名
    return parts.join(' · ');
  }

  static String provinceNameZh(String raw) =>
      _provinceZh[raw.trim()] ?? raw.trim();

  static String cityNameZh(String raw) =>
      _cityZh[raw.trim()] ?? raw.trim();

  static String countryNameZh(String code) =>
      _countryZh[code.trim().toUpperCase()] ?? code.trim();

  ContactExtraMeta withWechatTags(List<String> tags) => ContactExtraMeta(
        genderCode: genderCode,
        signature: signature,
        country: country,
        province: province,
        city: city,
        labelIds: labelIds,
        wechatTags: tags,
      );

  static const Map<String, String> _countryZh = {
    'CN': '中国',
    'HK': '中国香港',
    'MO': '中国澳门',
    'TW': '中国台湾',
    'US': '美国',
    'CA': '加拿大',
    'GB': '英国',
    'AU': '澳大利亚',
    'JP': '日本',
    'SG': '新加坡',
    'DE': '德国',
    'FR': '法国',
    'NZ': '新西兰',
    'KR': '韩国',
  };

  static const Map<String, String> _provinceZh = {
    'Beijing': '北京',
    'Tianjin': '天津',
    'Hebei': '河北',
    'Shanxi': '山西',
    'Inner Mongolia': '内蒙古',
    'Nei Mongol': '内蒙古',
    'Liaoning': '辽宁',
    'Jilin': '吉林',
    'Heilongjiang': '黑龙江',
    'Shanghai': '上海',
    'Jiangsu': '江苏',
    'Zhejiang': '浙江',
    'Anhui': '安徽',
    'Fujian': '福建',
    'Jiangxi': '江西',
    'Shandong': '山东',
    'Henan': '河南',
    'Hubei': '湖北',
    'Hunan': '湖南',
    'Guangdong': '广东',
    'Guangxi': '广西',
    'Hainan': '海南',
    'Chongqing': '重庆',
    'Sichuan': '四川',
    'Guizhou': '贵州',
    'Yunnan': '云南',
    'Tibet': '西藏',
    'Xizang': '西藏',
    'Shaanxi': '陕西',
    'Gansu': '甘肃',
    'Qinghai': '青海',
    'Ningxia': '宁夏',
    'Xinjiang': '新疆',
    'Taiwan': '中国台湾',
    'Hong Kong': '中国香港',
    'Hongkong': '中国香港',
    'Macao': '中国澳门',
    'Macau': '澳门',
    'Moscow': '莫斯科',
  };

  static const Map<String, String> _cityZh = {
    'Harbin': '哈尔滨',
    'Qiqihar': '齐齐哈尔',
    'Mudanjiang': '牡丹江',
    'Jiamusi': '佳木斯',
    'Daqing': '大庆',
    'Hulunbeier': '呼伦贝尔',
    'Hulunbuir': '呼伦贝尔',
    'Shenyang': '沈阳',
    'Dalian': '大连',
    'Changchun': '长春',
    'Shijiazhuang': '石家庄',
    'Tangshan': '唐山',
    'Taiyuan': '太原',
    'Jinan': '济南',
    'Qingdao': '青岛',
    'Zhengzhou': '郑州',
    'Luoyang': '洛阳',
    'Nanjing': '南京',
    'Suzhou': '苏州',
    'Wuxi': '无锡',
    'Changzhou': '常州',
    'Nantong': '南通',
    'Hangzhou': '杭州',
    'Ningbo': '宁波',
    'Wenzhou': '温州',
    'Jiaxing': '嘉兴',
    'Hefei': '合肥',
    'Wuhan': '武汉',
    'Yichang': '宜昌',
    'Changsha': '长沙',
    'Nanchang': '南昌',
    'Fuzhou': '福州',
    'Xiamen': '厦门',
    'Quanzhou': '泉州',
    'Guangzhou': '广州',
    'Shenzhen': '深圳',
    'Dongguan': '东莞',
    'Foshan': '佛山',
    'Zhuhai': '珠海',
    'Huizhou': '惠州',
    'Nanning': '南宁',
    'Haikou': '海口',
    'Sanya': '三亚',
    'Chengdu': '成都',
    'Chongqing': '重庆',
    'Guiyang': '贵阳',
    'Kunming': '昆明',
    'Lhasa': '拉萨',
    'Xian': '西安',
    "Xi'an": '西安',
    'Lanzhou': '兰州',
    'Xining': '西宁',
    'Yinchuan': '银川',
    'Urumqi': '乌鲁木齐',
    'Hohhot': '呼和浩特',
    'Baotou': '包头',
    'Beijing': '北京',
    'Tianjin': '天津',
    'Shanghai': '上海',
  };
}

/// 极简、容错的 Protobuf wire-format 解析器（仅取 varint 与 length-delimited 字段）。
class ContactExtraBufferParser {
  const ContactExtraBufferParser._();

  static ContactExtraMeta parse(List<int>? bytes) {
    if (bytes == null || bytes.isEmpty) return const ContactExtraMeta();
    var gender = 0;
    var signature = '';
    var country = '';
    var province = '';
    var city = '';
    var labelIds = <int>[];

    for (final field in _fields(Uint8List.fromList(bytes))) {
      try {
        if (field.wireType == 0) {
          if (field.number == 2) gender = field.intValue ?? 0;
        } else if (field.wireType == 2) {
          final data = field.bytes;
          if (data == null) continue;
          switch (field.number) {
            case 4:
              signature = utf8.decode(data, allowMalformed: true).trim();
              break;
            case 5:
              country = utf8.decode(data, allowMalformed: true).trim();
              break;
            case 6:
              province = utf8.decode(data, allowMalformed: true).trim();
              break;
            case 7:
              city = utf8.decode(data, allowMalformed: true).trim();
              break;
            case 30:
              final raw = utf8.decode(data, allowMalformed: true);
              final ids = <int>[];
              for (final part in raw.split(RegExp(r'[,;，；\s]+'))) {
                final v = int.tryParse(part.trim());
                if (v != null && v > 0 && !ids.contains(v)) ids.add(v);
              }
              labelIds = ids;
              break;
          }
        }
      } catch (_) {
        // 单个字段损坏时忽略，继续解析其余字段
      }
    }

    return ContactExtraMeta(
      genderCode: gender,
      signature: signature,
      country: country,
      province: province,
      city: city,
      labelIds: labelIds,
    );
  }

  static List<_WireField> _fields(Uint8List b) {
    final out = <_WireField>[];
    var i = 0;
    while (i < b.length) {
      try {
        final tagRes = _varint(b, i);
        i = tagRes.$2;
        final tag = tagRes.$1;
        if (tag <= 0) break;
        final number = tag >> 3;
        final wire = tag & 0x7;
        if (wire == 0) {
          final v = _varint(b, i);
          i = v.$2;
          out.add(_WireField(number, 0, intValue: v.$1));
        } else if (wire == 2) {
          final lenRes = _varint(b, i);
          i = lenRes.$2;
          final len = lenRes.$1;
          if (len < 0 || i + len > b.length) break;
          out.add(_WireField(number, 2, bytes: b.sublist(i, i + len)));
          i += len;
        } else if (wire == 5) {
          i += 4;
        } else if (wire == 1) {
          i += 8;
        } else {
          break;
        }
      } catch (_) {
        break;
      }
    }
    return out;
  }

  static (int, int) _varint(Uint8List b, int start) {
    var shift = 0;
    var value = 0;
    var i = start;
    while (i < b.length && shift < 64) {
      final byte = b[i++];
      value |= (byte & 0x7f) << shift;
      if ((byte & 0x80) == 0) return (value, i);
      shift += 7;
    }
    throw const FormatException('Invalid varint');
  }
}

class _WireField {
  _WireField(this.number, this.wireType, {this.intValue, this.bytes});
  final int number;
  final int wireType;
  final int? intValue;
  final Uint8List? bytes;
}
