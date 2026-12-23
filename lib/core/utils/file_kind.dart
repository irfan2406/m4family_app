/// True when [url] points at a PDF (by its path, so `?v=2` or a `#page`
/// after the name does not hide it).
bool isPdfUrl(String url) {
  final path = Uri.tryParse(url.trim())?.path ?? url;
  return path.toLowerCase().endsWith('.pdf');
}
