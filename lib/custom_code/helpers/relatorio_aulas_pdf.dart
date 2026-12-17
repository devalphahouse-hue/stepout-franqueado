import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const _verde = PdfColor.fromInt(0xff0c5854);
const _laranja = PdfColor.fromInt(0xfff68f05);
const _claro = PdfColor.fromInt(0xffedf4f3);
const _cinza = PdfColor.fromInt(0xff5c6974);

/// Receives the existing export columns before CSV escaping, preserving records.
Future<Uint8List> gerarRelatorioAulasPdf({
  required List<List<String>> linhas,
  required DateTime inicio,
  required DateTime fim,
  required ByteData fonte,
  required ByteData fonteNegrito,
  DateTime? emissao,
  bool incluirDetalhes = false,
}) async {
  if (linhas.any((row) => row.length != 18)) {
    throw ArgumentError('Cada aula deve conter as 18 colunas da exportação.');
  }
  final regular = pw.Font.ttf(fonte);
  final bold = pw.Font.ttf(fonteNegrito);
  final pdf = pw.Document(
    title: 'Aulas finalizadas - Step Out',
    author: 'Step Out',
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  final formato = DateFormat('dd/MM/yyyy');
  final periodo = '${formato.format(inicio)} a ${formato.format(fim)}';
  final emitido = DateFormat('dd/MM/yyyy HH:mm').format(
      (emissao ?? DateTime.now()).toUtc().subtract(const Duration(hours: 3)));
  int quantidade(List<String> row, int index) => int.tryParse(row[index]) ?? 0;
  int minutos(List<String> row) {
    final f = DateFormat('dd/MM/yyyy HH:mm');
    final a = f.tryParseStrict('${row[0]} ${row[1]}');
    final b = f.tryParseStrict('${row[2]} ${row[3]}');
    return a != null && b != null && b.isAfter(a)
        ? b.difference(a).inMinutes
        : 0;
  }

  String horas(int n) => '${n ~/ 60}h${(n % 60).toString().padLeft(2, '0')}';
  String texto(String s) => s.trim().isEmpty ? 'Não informado' : s.trim();
  final professores = <String, List<List<String>>>{};
  for (final row in linhas) {
    professores.putIfAbsent(texto(row[5]), () => []).add(row);
  }
  final nomes = professores.keys.toList()..sort();
  int soma(Iterable<List<String>> rows, int i) =>
      rows.fold(0, (v, r) => v + quantidade(r, i));
  int duracao(Iterable<List<String>> rows) =>
      rows.fold(0, (v, r) => v + minutos(r));
  pw.Widget titulo(String t, String subtitulo) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 16),
      child:
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(t,
            style: pw.TextStyle(
                fontSize: 22, fontWeight: pw.FontWeight.bold, color: _verde)),
        pw.SizedBox(height: 5),
        pw.Text(subtitulo,
            style: const pw.TextStyle(fontSize: 10, color: _cinza)),
      ]));
  pw.Widget header(pw.Context context) => pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 18),
      padding: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _laranja, width: 3))),
      child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('STEP OUT',
                style: pw.TextStyle(
                    fontSize: 17,
                    fontWeight: pw.FontWeight.bold,
                    color: _verde)),
            pw.Text('AULAS FINALIZADAS  |  $periodo',
                style: const pw.TextStyle(fontSize: 8, color: _cinza)),
          ]));
  pw.Widget footer(pw.Context context) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 14),
      padding: const pw.EdgeInsets.only(top: 8),
      decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: PdfColors.grey300))),
      child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Uso interno | Emitido em $emitido (Brasília)',
                style: const pw.TextStyle(fontSize: 7, color: _cinza)),
            pw.Text('${context.pageNumber} / ${context.pagesCount}',
                style: const pw.TextStyle(fontSize: 8, color: _cinza)),
          ]));
  pw.Widget indicador(String valor, String rotulo) => pw.Expanded(
      child: pw.Container(
          margin: const pw.EdgeInsets.only(right: 8),
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
              color: _claro, borderRadius: pw.BorderRadius.circular(8)),
          child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(valor,
                    style: pw.TextStyle(
                        fontSize: 23,
                        fontWeight: pw.FontWeight.bold,
                        color: _verde)),
                pw.SizedBox(height: 5),
                pw.Text(rotulo,
                    style: const pw.TextStyle(fontSize: 9, color: _cinza)),
              ])));
  pw.Widget tabela(List<String> cabecalho, List<List<String>> dados,
          List<double> larguras) =>
      pw.Table(
          columnWidths: {
            for (var i = 0; i < larguras.length; i++)
              i: pw.FlexColumnWidth(larguras[i])
          },
          border: const pw.TableBorder(
              horizontalInside:
                  pw.BorderSide(color: PdfColors.grey200, width: .5)),
          children: [
            pw.TableRow(
                repeat: true,
                decoration: const pw.BoxDecoration(color: _verde),
                children: [
                  for (final cell in cabecalho)
                    pw.Padding(
                        padding: const pw.EdgeInsets.all(9),
                        child: pw.Text(cell,
                            style: pw.TextStyle(
                                fontSize: 8,
                                color: PdfColors.white,
                                fontWeight: pw.FontWeight.bold))),
                ]),
            for (var n = 0; n < dados.length; n++)
              pw.TableRow(
                  decoration: pw.BoxDecoration(
                      color: n.isEven ? _claro : PdfColors.white),
                  children: [
                    for (final cell in dados[n])
                      pw.Padding(
                          padding: const pw.EdgeInsets.all(8),
                          child: pw.Text(cell,
                              style: const pw.TextStyle(fontSize: 8.5))),
                  ]),
          ]);
  pw.MultiPage pagina(List<pw.Widget> Function(pw.Context) build,
          {bool retrato = false}) =>
      pw.MultiPage(
        pageFormat: retrato ? PdfPageFormat.a4 : PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(32),
        header: header,
        footer: footer,
        build: build,
        maxPages: 10000,
        theme: pw.ThemeData.withFont(base: regular, bold: bold)
            .copyWith(defaultTextStyle: const pw.TextStyle(fontSize: 10)),
      );
  pdf.addPage(pagina((_) => [
        titulo('Relatório de aulas finalizadas',
            'Visão geral do período de $periodo. Horários de Brasília.'),
        pw.Row(children: [
          indicador('${linhas.length}', 'Aulas finalizadas'),
          indicador('${professores.length}', 'Professores'),
          indicador(horas(duracao(linhas)), 'Horas de aulas registradas'),
          indicador('${soma(linhas, 10)}', 'Presenças registradas'),
        ]),
        pw.SizedBox(height: 23),
        pw.Text('Resumo por professor',
            style: pw.TextStyle(
                fontSize: 14, fontWeight: pw.FontWeight.bold, color: _verde)),
        pw.SizedBox(height: 10),
        tabela([
          'Professor',
          'Aulas',
          'Horas',
          'Convidados',
          'Presentes'
        ], [
          for (final nome in nomes)
            [
              nome,
              '${professores[nome]!.length}',
              horas(duracao(professores[nome]!)),
              '${soma(professores[nome]!, 8)}',
              '${soma(professores[nome]!, 10)}'
            ],
        ], [
          4,
          1,
          1.3,
          1.3,
          1.3
        ]),
        pw.SizedBox(height: 12),
        pw.Text(
            'Convidados e presentes são somados por aula; não representam alunos únicos. '
            'As horas correspondem aos intervalos de início e término cadastrados. '
            'Somente aulas com status Finalizada integram este relatório.',
            style: const pw.TextStyle(fontSize: 8, color: _cinza)),
        if (linhas.isEmpty)
          pw.Padding(
              padding: const pw.EdgeInsets.only(top: 20),
              child: pw.Text('Nenhuma aula finalizada no período.')),
      ]));
  if (linhas.isNotEmpty) {
    pdf.addPage(pagina((_) => [
          titulo(
              'Relação de aulas',
              incluirDetalhes
                  ? 'Ordem cronológica. A referência identifica os detalhes nas páginas seguintes.'
                  : 'Ordem cronológica das aulas realizadas no período.'),
          tabela([
            'Ref.',
            'Data',
            'Horário',
            'Turma',
            'Professor',
            'Presenças'
          ], [
            for (var i = 0; i < linhas.length; i++)
              [
                '${i + 1}'.padLeft(3, '0'),
                linhas[i][0],
                linhas[i][0] == linhas[i][2]
                    ? '${linhas[i][1]} - ${linhas[i][3]}'
                    : '${linhas[i][1]} até ${linhas[i][2]} ${linhas[i][3]}',
                texto(linhas[i][4]),
                texto(linhas[i][5]),
                '${linhas[i][10]} / ${linhas[i][8]}',
              ],
          ], [
            .5,
            1.05,
            1.35,
            3.2,
            2.4,
            .9
          ]),
          pw.SizedBox(height: 10),
          pw.Text(
              'Presenças: quantidade de presentes / convidados registrada em cada aula.',
              style: const pw.TextStyle(fontSize: 8, color: _cinza)),
        ]));
  }
  // Details use separate, bounded text blocks so long notes span pages safely.
  Iterable<String> partes(String value) sync* {
    var rest = value.trim();
    while (rest.isNotEmpty) {
      var end = rest.length > 650 ? 650 : rest.length;
      final quebras = RegExp('\n').allMatches(rest.substring(0, end)).toList();
      if (quebras.length > 10) end = quebras[10].start + 1;
      if (end < rest.length) {
        final pos = rest.lastIndexOf(' ', end);
        if (pos > 350) end = pos;
      }
      yield rest.substring(0, end);
      rest = rest.substring(end).trimLeft();
    }
  }

  List<pw.Widget> campo(String label, String value) => [
        pw.Padding(
            padding: const pw.EdgeInsets.only(top: 12, bottom: 5),
            child: pw.Text(label,
                style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: _verde))),
        for (final parte in partes(texto(value)))
          pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Text(parte,
                  style: const pw.TextStyle(fontSize: 9, lineSpacing: 3))),
      ];
  if (incluirDetalhes && linhas.isNotEmpty) {
    pdf.addPage(pagina(
        (_) => [
              titulo('Detalhamento das aulas',
                  'Alunos, conteúdos e registros pedagógicos. As informações foram preservadas conforme o cadastro.'),
              for (var i = 0; i < linhas.length; i++) ...[
                pw.Header(
                    level: 1,
                    child: pw.Container(
                        width: double.infinity,
                        color: _claro,
                        padding: const pw.EdgeInsets.all(10),
                        child: pw.Text(
                            'Aula ${(i + 1).toString().padLeft(3, '0')} | ${linhas[i][0]} | ${texto(linhas[i][4])}',
                            style: pw.TextStyle(
                                fontSize: 12,
                                fontWeight: pw.FontWeight.bold,
                                color: _verde)))),
                pw.Text(
                    '${linhas[i][0]} ${linhas[i][1]} até ${linhas[i][2]} ${linhas[i][3]}  |  Professor: ${texto(linhas[i][5])}',
                    style: const pw.TextStyle(fontSize: 9)),
                pw.SizedBox(height: 5),
                pw.Text(
                    'Nível inicial: ${texto(linhas[i][6])}  |  Status: ${texto(linhas[i][7])}  |  Check-in do professor: ${texto(linhas[i][12])}',
                    style: const pw.TextStyle(fontSize: 9, color: _cinza)),
                ...campo('Alunos convidados (${linhas[i][8]})',
                    linhas[i][9].replaceAll(' | ', '\n')),
                ...campo(
                    'Alunos presentes (${linhas[i][10]})',
                    linhas[i][11].isEmpty
                        ? 'Nenhuma presença registrada.'
                        : linhas[i][11].replaceAll(' | ', '\n')),
                if (linhas[i][13].trim().isNotEmpty)
                  ...campo('Conteúdos do planning',
                      linhas[i][13].replaceAll(' | ', '\n')),
                if (linhas[i][14].trim().isNotEmpty)
                  ...campo('Conteúdos utilizados',
                      linhas[i][14].replaceAll(' | ', '\n')),
                if (linhas[i][15].trim().isNotEmpty)
                  ...campo('Anotações e comentários', linhas[i][15]),
                if (linhas[i][16].trim().isNotEmpty)
                  ...campo('Mural da aula', linhas[i][16]),
                if (linhas[i].sublist(13, 17).every((s) => s.trim().isEmpty))
                  ...campo('Registros pedagógicos',
                      'Nenhum conteúdo, comentário ou mural preenchido.'),
                pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 10, bottom: 16),
                    child: pw.Text('ID da aula: ${linhas[i][17]}',
                        style: const pw.TextStyle(fontSize: 7, color: _cinza))),
              ],
            ],
        retrato: true));
  }
  return pdf.save();
}
