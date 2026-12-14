import 'dart:async';
import '/backend/supabase/supabase.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
export 'cobranca_criada_model.dart';

class CobrancaCriadaWidget extends StatefulWidget {
  const CobrancaCriadaWidget({super.key, required this.idCobranca});
  final String? idCobranca;
  @override
  State<CobrancaCriadaWidget> createState() => _CobrancaCriadaWidgetState();
}

class _CobrancaCriadaWidgetState extends State<CobrancaCriadaWidget> {
  Timer? _timer;
  bool _checking = false;
  bool _copied = false;
  String _status = 'loading';
  String? _recipient;
  String get _link => Uri.https('aluno.stepout.com.br', '/cobranca',
      {'idcobranca': widget.idCobranca ?? ''}).toString();

  @override
  void initState() {
    super.initState();
    _checkEmail();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _checkEmail());
  }

  Future<void> _checkEmail() async {
    if (_checking) return;
    _checking = true;
    try {
      final response = await SupaFlow.client.functions.invoke(
          'invoice-email-status',
          body: {'invoice_id': widget.idCobranca});
      final data = response.data as Map;
      if (!mounted) return;
      setState(() {
        _status = data['status'] as String? ?? 'unknown';
        _recipient = data['recipient'] as String?;
      });
      if (_status == 'sent' || _status == 'cancelled' || _status == 'review') {
        _timer?.cancel();
      }
    } catch (_) {
      if (mounted) setState(() => _status = 'unknown');
    } finally {
      _checking = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _link));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final sent = _status == 'sent';
    final pending = ['loading', 'pending', 'processing'].contains(_status);
    final color = sent
        ? theme.primary
        : pending
            ? const Color(0xFF9A6500)
            : theme.error;
    final title = sent
        ? 'E-mail enviado'
        : pending
            ? 'Envio automático em andamento'
            : 'Envio ainda não confirmado';
    final description = sent
        ? 'O link de cobrança foi enviado para o e-mail abaixo. Oriente o aluno a conferir também o spam.'
        : pending
            ? 'A cobrança foi criada. O link será enviado automaticamente, sem precisar fazer mais nada.'
            : 'Não foi possível confirmar o envio. O link continua disponível para compartilhamento.';
    return Material(
      color: theme.primaryBackground,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(24, 20, 12, 20),
                  decoration: BoxDecoration(
                      color: theme.primary,
                      border: const Border(
                          bottom:
                              BorderSide(color: Color(0xFFF68F05), width: 3))),
                  child: Row(children: [
                    const Icon(Icons.mark_email_read_outlined,
                        color: Colors.white, size: 28),
                    const SizedBox(width: 12),
                    const Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text('STEP OUT',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  letterSpacing: 2)),
                          SizedBox(height: 5),
                          Text('Cobrança criada',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 22)),
                        ])),
                    IconButton(
                        tooltip: 'Fechar',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded,
                            color: Colors.white)),
                  ]),
                ),
                Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            Icon(
                                sent
                                    ? Icons.check_circle_outline_rounded
                                    : pending
                                        ? Icons.schedule_rounded
                                        : Icons.info_outline_rounded,
                                color: color,
                                size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(title,
                                    style: theme.titleSmall.copyWith(
                                        color: color,
                                        fontWeight: FontWeight.w700)))
                          ]),
                          const SizedBox(height: 12),
                          Text(description,
                              style: theme.bodyMedium.copyWith(
                                  color: theme.secondaryText, height: 1.5)),
                          if (_recipient != null) ...[
                            const SizedBox(height: 16),
                            Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                    color: theme.secondaryBackground,
                                    borderRadius: BorderRadius.circular(12)),
                                child: Row(children: [
                                  Icon(Icons.alternate_email_rounded,
                                      size: 18, color: theme.primary),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Text(_recipient!,
                                          style: theme.bodyMedium.copyWith(
                                              fontWeight: FontWeight.w600)))
                                ])),
                          ],
                          const SizedBox(height: 24),
                          Divider(height: 1, color: theme.alternate),
                          const SizedBox(height: 20),
                          Text('Compartilhar cobrança',
                              style: theme.titleSmall
                                  .copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 6),
                          Text(
                              'Se preferir, copie o link e envie diretamente ao aluno.',
                              style: theme.bodySmall.copyWith(
                                  color: theme.secondaryText, height: 1.5)),
                          const SizedBox(height: 12),
                          Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                  border: Border.all(color: theme.alternate),
                                  borderRadius: BorderRadius.circular(12)),
                              child: Text(_link,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.bodySmall
                                      .copyWith(color: theme.secondaryText))),
                          const SizedBox(height: 16),
                          SizedBox(
                              height: 48,
                              child: FilledButton.icon(
                                  onPressed: _copyLink,
                                  style: FilledButton.styleFrom(
                                      backgroundColor: theme.primary,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12))),
                                  icon: Icon(
                                      _copied
                                          ? Icons.check_rounded
                                          : Icons.copy_rounded,
                                      size: 18),
                                  label: Text(
                                      _copied
                                          ? 'Link copiado!'
                                          : 'Copiar link da cobrança',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700)))),
                        ])),
              ]),
        ),
      ),
    );
  }
}
