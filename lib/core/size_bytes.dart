// 共用体积文本解析：把「12.5 MB」这类展示文本换算为字节数。
// 提取自三处语义等价的私有实现（analytics_m4_sections / export_page / export_job_service），
// 保持原有解析规则与四舍五入口径不变。

int yzParseSizeBytes(String raw) {
  final m = RegExp(r'([\d.]+)\s*(B|KB|MB|GB)?', caseSensitive: false)
      .firstMatch(raw.trim());
  if (m == null) return 0;
  final v = double.tryParse(m.group(1) ?? '') ?? 0;
  final factor = switch ((m.group(2) ?? 'B').toUpperCase()) {
    'KB' => 1024,
    'MB' => 1024 * 1024,
    'GB' => 1024 * 1024 * 1024,
    _ => 1,
  };
  return (v * factor).round();
}
