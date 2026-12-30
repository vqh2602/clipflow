// Offline command vocabulary from the Flutter clipboard semantic query compiler.
enum AgentWords {
  static let searchWords = [
    "tìm", "kiếm", "cho tôi", "hiển thị", "show", "find", "search", "list", "探して", "検索", "見せて",
    "찾아", "검색", "보여", "finden", "suche", "zeig", "finde", "查找", "搜索", "显示", "列出",
  ]
  static let clipboardWords = [
    "clipboard", "clip ", "history", "lịch sử", "đã copy", "copied", "コピー", "クリップボード", "클립보드", "복사",
    "zwischenablage", "kopiert", "剪贴板", "历史记录",
  ]
  static let imageWords = [
    "ảnh", "hình", "image", "picture", "photo", "画像", "写真", "이미지", "사진", "bild", "foto", "图片", "图像",
    "照片",
  ]
  static let urlWords = [
    "link", "url", "đường dẫn", "website", "liên kết", "リンク", "링크", "verknüpfung", "verlinkung",
    "链接", "网址",
  ]
  static let codeWords = ["code", "mã nguồn", "đoạn mã", "コード", "코드", "quellcode", "代码"]
  static let jsonWords = ["json"]
  static let fileWords = ["file", "tệp", "ファイル", "파일", "datei", "文件"]
  static let emailWords = ["email", "e-mail", "メール", "이메일", "邮件"]
  static let phoneWords = ["phone", "số điện thoại", "電話", "전화번호", "telefonnummer", "手机号"]
  static let pinnedWords = ["đã ghim", "pinned", "ピン留め", "고정", "angeheftet", "已置顶"]
  static let retrievalMarkers = [
    "các", "những", "mấy", "hết", "tất cả", "nào", "bao nhiêu", "liệt kê", "đã copy", "vừa copy",
    "đã lưu", "lấy", "kê", "all", "any", "how many", "list", "copied", "saved", "my", "一覧", "すべて",
    "いくつ", "コピーした", "전체", "모두", "몇", "복사한", "목록", "alle", "wie viele", "liste", "kopiert", "meine",
    "所有", "多少",
  ]
  static let compositionWords = [
    "viết", "soạn", "tạo giúp", "dịch", "tóm tắt", "sửa lại", "viết lại", "write", "compose",
    "draft", "translate", "summarize", "rewrite", "fix", "書いて", "作成", "翻訳", "要約", "작성", "번역", "요약",
    "schreibe", "verfasse", "übersetze", "zusammenfassen", "翻译", "写一", "总结",
  ]
  static let explanationWords = [
    "là gì", "nghĩa là", "giải thích", "tại sao", "vì sao", "cách nào", "làm sao", "hướng dẫn",
    "what is", "what are", "explain", "why", "how do", "how to", "meaning of", "define", "とは", "なぜ",
    "説明", "どうやって", "무엇", "왜", "설명", "어떻게", "was ist", "warum", "erkläre", "erklären", "wie kann",
    "什么是", "解释", "为什么",
  ]
  static let todayWords = ["hôm nay", "today", "今日", "오늘", "heute", "今天"]
  static let yesterdayWords = ["hôm qua", "yesterday", "昨日", "어제", "gestern", "昨天"]
  static let last7Words = [
    "7 ngày qua", "7 ngày gần đây", "last 7 days", "past week", "過去7日", "지난 7일", "最近7天",
  ]
  static let previousWeekWords = ["tuần trước", "last week", "previous week", "letzte woche", "先週", "지난주", "上周"]
  static let last30Words = [
    "30 ngày qua", "30 ngày gần đây", "last 30 days", "過去30日", "지난 30일", "letzten 30 tage", "最近30天",
  ]
  static let semanticPhrases = [
    "có chứa", "chứa", "có chữ", "có", "với", "từ", "các", "những", "mục", "containing", "contains",
    "with", "from", "items", "copied", "を含む", "から", "の", "を", "が", "있는", "포함", "에서", "mit",
    "enthält", "aus", "die", "der", "das",
  ]
  static let knownExtensions = [
    "pdf", "png", "jpg", "jpeg", "webp", "gif", "svg", "txt", "md", "json", "dart", "js", "ts",
    "zip", "csv",
  ]
  static let fillerTokens = [
    "me", "my", "the", "a", "an", "all", "any", "some", "please", "give", "copied", "copy", "item",
    "items", "entry", "entries", "recent", "tôi", "của", "giúp", "hãy", "nào", "đã", "cái", "gì",
    "mir", "mich", "bitte", "zeige", "meine", "kopierte", "kopierten", "된", "있는", "해줘", "주세요", "して",
    "ください", "have", "ra", "줘", "한", "的", "我", "了", "复制", "请", "里", "有", "中", "包含", "er", "en", "do",
    "cho", "và",
  ]
}
