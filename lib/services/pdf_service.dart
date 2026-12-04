import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/question_model.dart';

/// Deneme PDF'inin seçenekleri (Deneme Oluştur ekranı)
class ExamOptions {
  final String title;
  final int questionsPerPage; // 1–4
  final bool solutionSpace; // sorunun altında kareli (5 mm, silik) işlem alanı
  final bool answerBubbles; // sorunun altında A–E (LGS'de A–D) işaretleme halkaları
  final bool answerKey; // sonda cevap anahtarı
  final bool solutions; // sonda çözüm fotoğrafları
  final bool notes; // sonda notlar

  const ExamOptions({
    this.title = 'Deneme',
    this.questionsPerPage = 2,
    this.solutionSpace = false,
    this.answerBubbles = true,
    this.answerKey = true,
    this.solutions = true,
    this.notes = true,
  });
}

/// Şık sayısı: LGS dört şıklı, diğer sınavlar beş
int choiceCountFor(String exam) => exam == 'LGS' ? 4 : 5;

/// "Matematik, Fizik ve 2 ders daha"
String subjectsLine(List<String> subjects) {
  final unique = <String>[];
  for (final s in subjects) {
    if (!unique.contains(s)) unique.add(s);
  }
  if (unique.length <= 3) return unique.join(', ');
  return '${unique.take(3).join(', ')} ve ${unique.length - 3} ders daha';
}

class PdfService {
  PdfService._();

  /// Deneme PDF'ini üretir (ağır iş arka planda, Isolate.run). Isolate'e yalnızca düz map'ler gider.
  static Future<Uint8List> buildExam(List<Question> questions, ExamOptions options) async {
    final data = await examPdfData(questions, options, DateTime.now());
    return Isolate.run(() => buildExamPdfBytes(data));
  }

  /// Isolate'e gidecek veri: sorular düz map, yazı tipleri bayt
  static Future<Map<String, dynamic>> examPdfData(List<Question> questions, ExamOptions options, DateTime now) async {
    Future<Uint8List> font(String weight) async =>
        (await rootBundle.load('assets/fonts/Quicksand-$weight.ttf')).buffer.asUint8List();
    return {
      'questions': [
        for (final q in questions)
          {
            'subject': q.subject,
            'topic': q.topic,
            'category': q.category,
            'note': q.note,
            'imagePath': q.imagePath,
            'solutionImagePath': q.solutionImagePath,
            'correctAnswer': q.correctAnswer,
            'choices': choiceCountFor(q.exam),
          },
      ],
      'title': options.title.trim().isEmpty ? 'Deneme' : options.title.trim(),
      'questionsPerPage': options.questionsPerPage.clamp(1, 4),
      'solutionSpace': options.solutionSpace,
      'answerBubbles': options.answerBubbles,
      'answerKey': options.answerKey,
      'solutions': options.solutions,
      'notes': options.notes,
      'date': DateFormat('dd.MM.yyyy').format(now),
      'fontRegular': await font('Regular'),
      'fontSemiBold': await font('SemiBold'),
      'fontBold': await font('Bold'),
    };
  }
}

// --- PDF çizimi (Isolate içinde çalışır; yalnızca düz veri kullanır) ---

const _forest = PdfColor.fromInt(0xFF1A3626);
const _sage = PdfColor.fromInt(0xFF6E7D48);
const _oat = PdfColor.fromInt(0xFFF4F1EA);
const _line = PdfColor.fromInt(0xFFDAD6CC);
const _muted = PdfColor.fromInt(0xFF5F6B63);

class _Fonts {
  final pw.Font regular;
  final pw.Font semiBold;
  final pw.Font bold;
  _Fonts(this.regular, this.semiBold, this.bold);
}

/// Deneme PDF'inin baytları. Sırayla: soru sayfaları (ilk sayfada başlık ve ad/süre alanları),
/// cevap anahtarı, çözüm fotoğrafları, notlar. Son üçü yalnızca seçiliyse ve içerik varsa eklenir.
Future<Uint8List> buildExamPdfBytes(Map<String, dynamic> data) async {
  final questions = (data['questions'] as List).cast<Map<String, dynamic>>();
  final fonts = _Fonts(
    pw.Font.ttf((data['fontRegular'] as Uint8List).buffer.asByteData()),
    pw.Font.ttf((data['fontSemiBold'] as Uint8List).buffer.asByteData()),
    pw.Font.ttf((data['fontBold'] as Uint8List).buffer.asByteData()),
  );
  final theme = pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold, fontFallback: [fonts.regular]);
  final doc = pw.Document(theme: theme, title: data['title'] as String, creator: 'Zen Studyo');

  // Görseller bir kez okunur; okunamayan görsel tüm PDF'i bozmasın, kartta not düşülür
  pw.MemoryImage? load(String? path) {
    if (path == null) return null;
    try {
      return pw.MemoryImage(File(path).readAsBytesSync());
    } catch (_) {
      return null;
    }
  }

  final images = [for (final q in questions) load(q['imagePath'] as String?)];
  final perPage = data['questionsPerPage'] as int;
  pw.Widget footer(pw.Context context) => _footer(context, fonts);

  for (var start = 0; start < questions.length; start += perPage) {
    final end = (start + perPage).clamp(0, questions.length);
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 20),
      theme: theme,
      build: (context) {
        final cards = [
          for (var i = start; i < end; i++)
            _questionCard(i + 1, questions[i], images[i], data, fonts),
        ];
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            if (start == 0) _examHeader(data, questions, fonts),
            pw.Expanded(child: _grid(cards, perPage)),
            footer(context),
          ],
        );
      },
    ));
  }

  final withAnswer = questions.where((q) => q['correctAnswer'] != null).length;
  if ((data['answerKey'] as bool) && withAnswer > 0) {
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 20),
      theme: theme,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          _sectionTitle('Cevap Anahtarı', withAnswer == questions.length ? null : 'Cevabı girilmemiş sorular – ile gösterildi.', fonts),
          pw.Expanded(child: _answerKey(questions, fonts)),
          footer(context),
        ],
      ),
    ));
  }

  if (data['solutions'] as bool) {
    final solved = <int>[
      for (var i = 0; i < questions.length; i++)
        if (questions[i]['solutionImagePath'] != null) i,
    ];
    for (var s = 0; s < solved.length; s += 2) {
      final pair = solved.skip(s).take(2).toList();
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 20),
        theme: theme,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            if (s == 0) _sectionTitle('Çözümler', null, fonts),
            for (final i in pair)
              pw.Expanded(child: _solutionBlock(i + 1, questions[i], load(questions[i]['solutionImagePath'] as String?), fonts)),
            if (pair.length == 1) pw.Expanded(child: pw.SizedBox()),
            footer(context),
          ],
        ),
      ));
    }
  }

  final noted = <int>[
    for (var i = 0; i < questions.length; i++)
      if ((questions[i]['note'] as String?)?.trim().isNotEmpty == true) i,
  ];
  if ((data['notes'] as bool) && noted.isNotEmpty) {
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 20),
      theme: theme,
      footer: footer,
      build: (context) => [
        _sectionTitle('Notlar', null, fonts),
        for (final i in noted) _noteBlock(i + 1, questions[i], fonts),
      ],
    ));
  }

  return doc.save();
}

pw.Widget _examHeader(Map<String, dynamic> data, List<Map<String, dynamic>> questions, _Fonts fonts) {
  final subjects = subjectsLine([for (final q in questions) q['subject'] as String]);
  pw.Widget field(String label, int flex) => pw.Expanded(
        flex: flex,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label, style: pw.TextStyle(font: fonts.semiBold, fontSize: 8, color: _muted)),
            pw.SizedBox(height: 14),
            pw.Container(height: 0.8, color: _muted),
          ],
        ),
      );
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 10),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(data['title'] as String, style: pw.TextStyle(font: fonts.bold, fontSize: 22, color: _forest)),
        pw.SizedBox(height: 3),
        pw.Text(
          '${data['date']}  ·  ${questions.length} soru  ·  $subjects',
          style: pw.TextStyle(font: fonts.regular, fontSize: 10, color: _muted),
        ),
        pw.SizedBox(height: 10),
        pw.Container(
          padding: const pw.EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: const pw.BoxDecoration(color: _oat, borderRadius: pw.BorderRadius.all(pw.Radius.circular(8))),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              field('Ad Soyad', 4),
              pw.SizedBox(width: 14),
              field('Süre', 2),
              pw.SizedBox(width: 14),
              field('Doğru', 1),
              pw.SizedBox(width: 10),
              field('Yanlış', 1),
              pw.SizedBox(width: 10),
              field('Boş', 1),
            ],
          ),
        ),
      ],
    ),
  );
}

pw.Widget _grid(List<pw.Widget> cards, int perPage) {
  if (perPage == 4) {
    pw.Widget cell(int i) => pw.Expanded(child: i < cards.length ? cards[i] : pw.SizedBox());
    return pw.Column(children: [
      pw.Expanded(child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [cell(0), cell(1)])),
      pw.Expanded(child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [cell(2), cell(3)])),
    ]);
  }
  // Son sayfada daha az soru varsa da kartlar aynı boyda kalsın
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      for (final card in cards) pw.Expanded(child: card),
      for (var i = cards.length; i < perPage; i++) pw.Expanded(child: pw.SizedBox()),
    ],
  );
}

pw.Widget _numberBadge(int number, _Fonts fonts) => pw.Container(
      width: 20,
      height: 20,
      alignment: pw.Alignment.center,
      decoration: const pw.BoxDecoration(color: _forest, shape: pw.BoxShape.circle),
      child: pw.Text('$number', style: pw.TextStyle(font: fonts.bold, fontSize: 9, color: PdfColors.white)),
    );

pw.Widget _titleRow(int number, Map<String, dynamic> q, _Fonts fonts, {String? suffix}) {
  final category = (q['category'] as String?)?.trim();
  return pw.Row(
    children: [
      _numberBadge(number, fonts),
      pw.SizedBox(width: 8),
      pw.Expanded(
        child: pw.RichText(
          maxLines: 1,
          overflow: pw.TextOverflow.clip,
          text: pw.TextSpan(children: [
            pw.TextSpan(text: q['subject'] as String, style: pw.TextStyle(font: fonts.semiBold, fontSize: 10, color: _forest)),
            pw.TextSpan(text: '  ·  ${q['topic']}', style: pw.TextStyle(font: fonts.regular, fontSize: 9.5, color: _muted)),
            if (suffix != null) pw.TextSpan(text: '  ·  $suffix', style: pw.TextStyle(font: fonts.regular, fontSize: 9.5, color: _muted)),
          ]),
        ),
      ),
      if (category != null && category.isNotEmpty)
        pw.Container(
          margin: const pw.EdgeInsets.only(left: 6),
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: const pw.BoxDecoration(color: _oat, borderRadius: pw.BorderRadius.all(pw.Radius.circular(6))),
          child: pw.Text(category, style: pw.TextStyle(font: fonts.semiBold, fontSize: 8, color: _sage)),
        ),
    ],
  );
}

pw.Widget _imageOrMissing(pw.MemoryImage? image, _Fonts fonts) {
  if (image != null) return pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain));
  return pw.Center(
    child: pw.Text('Görsel bulunamadı', style: pw.TextStyle(font: fonts.regular, fontSize: 10, color: _muted)),
  );
}

pw.Widget _questionCard(int number, Map<String, dynamic> q, pw.MemoryImage? image, Map<String, dynamic> data, _Fonts fonts) {
  final choices = q['choices'] as int;
  return pw.Container(
    margin: const pw.EdgeInsets.all(4),
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: _line, width: 1),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _titleRow(number, q, fonts),
        pw.SizedBox(height: 8),
        pw.Expanded(flex: 3, child: _imageOrMissing(image, fonts)),
        if (data['solutionSpace'] as bool)
          pw.Expanded(
            flex: 2,
            child: pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6),
              child: _squaredArea(),
            ),
          ),
        if (data['answerBubbles'] as bool) ...[
          pw.SizedBox(height: 8),
          pw.Row(
            children: [
              for (var i = 0; i < choices; i++)
                pw.Container(
                  width: 17,
                  height: 17,
                  margin: const pw.EdgeInsets.only(right: 7),
                  alignment: pw.Alignment.center,
                  decoration: pw.BoxDecoration(shape: pw.BoxShape.circle, border: pw.Border.all(color: _muted, width: 0.8)),
                  child: pw.Text(String.fromCharCode(65 + i), style: pw.TextStyle(font: fonts.semiBold, fontSize: 8, color: _muted)),
                ),
            ],
          ),
        ],
      ],
    ),
  );
}

/// Kareli defter kâğıdındaki gibi silik ızgara (çözüm alanı)
const double squareSize = 5 * PdfPageFormat.mm;
// Açık gri-mavi, defter karesi gibi silik. Uygulama içi önizleme (Android'in PDF çizicisi) sayfayı
// ~125 dpi'da yumuşatmasız çiziyor: bir pikselden ince çizgiler konumuna göre hiç çizilmiyor, kareler
// nokta nokta görünüyordu (PDF'in kendisi doğruydu). 1 pt her konumda en az bir piksel; açık ton
// kâğıtta silik tutar.
const _gridColor = PdfColor.fromInt(0xFFD8E0E7);
const _gridLineWidth = 1.0;

/// Çözüm alanı: 5 mm kareler. Kareler alana ortalanır, kenarlarda yarım kare kalsa bile iki yan eşit
/// olur; çerçeve çizilmez, ızgara kâğıdın kendisi gibi durur.
pw.Widget _squaredArea() => pw.CustomPaint(
      size: const PdfPoint(double.infinity, double.infinity),
      painter: (canvas, size) {
        canvas
          ..setStrokeColor(_gridColor)
          ..setLineWidth(_gridLineWidth);
        final offsetX = (size.x % squareSize) / 2;
        final offsetY = (size.y % squareSize) / 2;
        for (var x = offsetX; x <= size.x + 0.01; x += squareSize) {
          canvas
            ..moveTo(x, 0)
            ..lineTo(x, size.y);
        }
        canvas.strokePath();
        for (var y = offsetY; y <= size.y + 0.01; y += squareSize) {
          canvas
            ..moveTo(0, y)
            ..lineTo(size.x, y);
        }
        canvas.strokePath();
      },
    );

pw.Widget _sectionTitle(String title, String? subtitle, _Fonts fonts) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 12),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(title, style: pw.TextStyle(font: fonts.bold, fontSize: 18, color: _forest)),
          if (subtitle != null) ...[
            pw.SizedBox(height: 2),
            pw.Text(subtitle, style: pw.TextStyle(font: fonts.regular, fontSize: 9.5, color: _muted)),
          ],
          pw.SizedBox(height: 6),
          pw.Container(height: 1.2, width: 40, color: _forest),
        ],
      ),
    );

/// 5 sütunlu cevap anahtarı: "12  C"; cevabı olmayan soru "–"
pw.Widget _answerKey(List<Map<String, dynamic>> questions, _Fonts fonts) {
  const columns = 5;
  final rows = <pw.TableRow>[];
  for (var r = 0; r < questions.length; r += columns) {
    rows.add(pw.TableRow(children: [
      for (var i = r; i < r + columns; i++)
        i < questions.length
            ? pw.Container(
                padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.6))),
                child: pw.Row(children: [
                  pw.SizedBox(
                    width: 26,
                    child: pw.Text('${i + 1}.', style: pw.TextStyle(font: fonts.semiBold, fontSize: 10, color: _muted)),
                  ),
                  pw.Text(
                    (questions[i]['correctAnswer'] as String?) ?? '–',
                    style: pw.TextStyle(font: fonts.bold, fontSize: 12, color: _forest),
                  ),
                ]),
              )
            : pw.SizedBox(),
    ]));
  }
  return pw.Align(alignment: pw.Alignment.topLeft, child: pw.Table(children: rows));
}

pw.Widget _solutionBlock(int number, Map<String, dynamic> q, pw.MemoryImage? image, _Fonts fonts) {
  final answer = q['correctAnswer'] as String?;
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 10),
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: _line, width: 1),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(10)),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _titleRow(number, q, fonts, suffix: answer == null ? null : 'Cevap: $answer'),
        pw.SizedBox(height: 8),
        pw.Expanded(child: _imageOrMissing(image, fonts)),
      ],
    ),
  );
}

pw.Widget _noteBlock(int number, Map<String, dynamic> q, _Fonts fonts) => pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 12),
      padding: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.6))),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          _titleRow(number, q, fonts),
          pw.SizedBox(height: 6),
          pw.Padding(
            padding: const pw.EdgeInsets.only(left: 28),
            child: pw.Text((q['note'] as String).trim(), style: pw.TextStyle(font: fonts.regular, fontSize: 10.5)),
          ),
        ],
      ),
    );

pw.Widget _footer(pw.Context context, _Fonts fonts) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('Zen Studyo', style: pw.TextStyle(font: fonts.semiBold, fontSize: 8, color: _muted)),
          pw.Text('Sayfa ${context.pageNumber} / ${context.pagesCount}', style: pw.TextStyle(font: fonts.regular, fontSize: 8, color: _muted)),
        ],
      ),
    );
