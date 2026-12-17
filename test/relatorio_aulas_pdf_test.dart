import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import '../lib/custom_code/helpers/relatorio_aulas_pdf.dart';

void main() {
  Future<Uint8List> gerar(List<List<String>> linhas, {bool detalhes = false}) =>
      gerarRelatorioAulasPdf(
        linhas: linhas,
        inicio: DateTime(2026, 12, 1),
        fim: DateTime(2026, 12, 17),
        fonte: ByteData.sublistView(
            File('assets/fonts/Lato-Regular.ttf').readAsBytesSync()),
        fonteNegrito: ByteData.sublistView(
            File('assets/fonts/Lato-Bold.ttf').readAsBytesSync()),
        incluirDetalhes: detalhes,
      );
  test('Long multiline records and accented names paginate without overflowing',
      () async {
    final row = [
      '01/12/2026',
      '23:00',
      '02/12/2026',
      '01:00',
      'Reposição - João',
      'Élise',
      'Módulo 1',
      'Finalizada',
      '2',
      'João | Cláudia',
      '0',
      '',
      'Não',
      'Conteúdo com acentuação',
      '',
      List.filled(160, 'Anotação: revisão, perguntas e respostas.').join('\n'),
      '',
      'id-aula'
    ];
    final bytes = await gerar([row], detalhes: true);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(bytes.length, greaterThan(1000));
  });
  test('Malformed data is rejected instead of silently shifting report columns',
      () async {
    await expectLater(
        gerar([
          ['incompleta']
        ]),
        throwsArgumentError);
  });
  test('An empty period still generates a valid summary', () async {
    expect(String.fromCharCodes((await gerar([])).take(4)), '%PDF');
  });
}
