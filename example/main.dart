// Renders the same Arabic invoice twice on one page: the right column with
// `ShapedFont.ttf` (this package), the left with `pw.Font.ttf` (plain pdf),
// so example/invoice.pdf is its own before/after. The second page does the same
// for `ArabicText` and `pw.Text`, both with `ShapedFont`.
//
// Run from the repository root: dart run example/main.dart
import 'dart:io';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_opentype/pdf_opentype.dart';

Future<void> main() async {
  final bytes =
      File('test/fonts/Cairo-VF.ttf').readAsBytesSync().buffer.asByteData();

  final shaped = ShapedFont.ttf(bytes);
  final plain = pw.Font.ttf(bytes);
  // Latin in its own span keeps it out of the fallback path (see README).
  final latin = pw.Font.ttf(bytes);

  final doc = pw.Document(title: 'pdf_opentype example');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      build: (context) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
                child: invoice('ShapedFont.ttf (pdf_opentype)', shaped, latin)),
            pw.SizedBox(width: 24),
            pw.Expanded(
                child: invoice('pw.Font.ttf (pdf alone)', plain, latin)),
          ],
        ),
      ],
    ),
  );
  final amiri = ShapedFont.ttf(File('test/fonts/Amiri-Regular.ttf')
      .readAsBytesSync()
      .buffer
      .asByteData());
  doc.addPage(
    pw.Page(
      pageFormat: const PdfPageFormat(440, 215, marginAll: 20),
      build: (context) => mixedText(amiri, latin),
    ),
  );
  File('example/invoice.pdf').writeAsBytesSync(await doc.save());
  stdout.writeln('wrote example/invoice.pdf');
}

pw.Widget invoice(String caption, pw.Font font, pw.Font latin) {
  final body = pw.TextStyle(font: font, fontSize: 12);
  final title = pw.TextStyle(font: font, fontSize: 26);
  final small = pw.TextStyle(font: font, fontSize: 9, color: PdfColors.grey700);

  pw.Widget cell(String s, {pw.TextAlign align = pw.TextAlign.right}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: pw.Text(s,
            style: body, textAlign: align, textDirection: pw.TextDirection.rtl),
      );

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Text(caption,
          style:
              pw.TextStyle(font: latin, fontSize: 9, color: PdfColors.grey600),
          textDirection: pw.TextDirection.ltr),
      pw.SizedBox(height: 8),
      pw.Text('فاتورة', style: title),
      pw.SizedBox(height: 6),
      pw.RichText(
        textDirection: pw.TextDirection.rtl,
        text: pw.TextSpan(style: body, children: [
          const pw.TextSpan(text: 'العميل: '),
          pw.TextSpan(
              text: 'Société Atlas SARL',
              style: pw.TextStyle(font: latin, fontSize: 12)),
        ]),
      ),
      pw.Text('رقم الفاتورة 14 · التاريخ 28/12/2026', style: body),
      pw.SizedBox(height: 12),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
        columnWidths: const {
          0: pw.FlexColumnWidth(3.2),
          1: pw.FlexColumnWidth(1.6),
          2: pw.FlexColumnWidth(2.6)
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: PdfColors.grey200),
            children: [cell('الصنف'), cell('الكمية'), cell('السعر')],
          ),
          pw.TableRow(children: [
            cell('زيت زيتون بكر ممتاز، لتر'),
            cell('2'),
            cell('1 250,50 DA')
          ]),
          pw.TableRow(children: [
            cell('تمر دقلة نور عبوة 500 غ'),
            cell('5'),
            cell('3 600,00 DA')
          ]),
          pw.TableRow(children: [
            cell('عسل جبلي طبيعي'),
            cell('1'),
            cell('4 800,00 DA')
          ]),
        ],
      ),
      pw.SizedBox(height: 10),
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('9 650,50 DA', style: body),
          pw.Text('المجموع الإجمالي شاملاً الرسوم', style: body),
        ],
      ),
      pw.SizedBox(height: 18),
      pw.Text('شُكْرًا لِتَعَامُلِكُمْ مَعَنَا',
          style: pw.TextStyle(font: font, fontSize: 16)),
      pw.SizedBox(height: 6),
      pw.Text('الأسعار بالدينار الجزائري، تشمل جميع الرسوم.', style: small),
    ],
  );
}

/// The same three texts with `pw.Text` on the left and [ArabicText] on the
/// right.
pw.Widget mixedText(pw.Font font, pw.Font latin) {
  final style = pw.TextStyle(font: font, fontSize: 16);
  const phone = '+213 555 12 34 56';

  pw.Widget column(String caption, List<pw.Widget> texts) => pw.SizedBox(
        width: 190,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(caption,
                style: pw.TextStyle(
                    font: latin, fontSize: 9, color: PdfColors.grey600)),
            for (final text in texts)
              pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 8), child: text),
          ],
        ),
      );
  pw.Widget plain(String s) =>
      pw.Text(s, style: style, textDirection: pw.TextDirection.rtl);

  return pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      column('pw.Text', [
        plain('اشتريت هاتف Samsung Galaxy Ultra جديد'),
        plain('اتصل على $phone'),
        plain('سعر:100 (نص)'),
      ]),
      column('ArabicText', [
        ArabicText('اشتريت هاتف Samsung Galaxy Ultra جديد', style: style),
        ArabicText('اتصل على ${ArabicText.ltr(phone)}', style: style),
        ArabicText('سعر:100 (نص)', style: style),
      ]),
    ],
  );
}
