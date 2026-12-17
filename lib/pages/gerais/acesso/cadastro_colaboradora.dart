import 'package:flutter/material.dart';
import '/backend/supabase/supabase.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/flutter_flow/flutter_flow_theme.dart';

class CadastroColaboradora extends StatefulWidget {
  const CadastroColaboradora({super.key});

  @override
  State<CadastroColaboradora> createState() => _CadastroColaboradoraState();
}

class _CadastroColaboradoraState extends State<CadastroColaboradora> {
  final _form = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _email = TextEditingController();
  bool _salvando = false;

  @override
  void dispose() {
    _nome.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _validarCadastro() async {
    if (_salvando) return;
    if (!_form.currentState!.validate()) return;
    setState(() => _salvando = true);
    var mensagem = 'Não foi possível concluir o cadastro. Tente novamente.';
    try {
      final response = await SupaFlow.client.functions.invoke(
        'create-franchise-collaborator',
        body: {
          'franchise_id': FFAppState().idfranquia,
          'nome': _nome.text.trim(),
          'email': _email.text.trim().toLowerCase(),
        },
      );
      if (response.data is Map && response.data['success'] == true) {
        final destinatario = response.data['recipient'] ?? _email.text.trim();
        mensagem = response.data['email_status'] == 'sent'
            ? response.data['existing'] == true
                ? 'Este acesso já existe. O e-mail de acesso já foi enviado para $destinatario.'
                : 'Acesso criado. O e-mail com a senha provisória foi enviado para $destinatario.'
            : response.data['email_status'] == 'existing'
                ? 'Este e-mail já tem acesso. A senha atual foi mantida; use Esqueci minha senha se necessário.'
                : response.data['email_status'] == 'review'
                    ? 'Acesso criado, mas o envio para $destinatario precisa ser verificado pelo suporte.'
                    : 'Acesso criado. O e-mail para $destinatario está em processamento e será enviado automaticamente.';
        _nome.clear();
        _email.clear();
      }
    } on FunctionException catch (error) {
      if (error.details is Map && error.details['error'] is String) {
        mensagem = error.details['error'] as String;
      }
    } catch (_) {
      mensagem =
          'Não foi possível confirmar o cadastro. Confira a conexão e tente novamente.';
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(mensagem)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final borda = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: theme.alternate),
    );
    InputDecoration decoracao(String label, IconData icon) => InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, size: 20, color: theme.secondaryText),
          filled: true,
          fillColor: theme.secondaryBackground,
          border: borda,
          enabledBorder: borda,
          focusedBorder: borda.copyWith(
            borderSide: BorderSide(color: theme.primary, width: 1.5),
          ),
        );

    final nome = TextFormField(
      enabled: !_salvando,
      maxLength: 160,
      controller: _nome,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.name],
      decoration: decoracao('Nome completo', Icons.person_outline_rounded),
      validator: (value) => (value ?? '').trim().isEmpty
          ? 'Informe o nome da colaboradora.'
          : null,
    );
    final email = TextFormField(
      enabled: !_salvando,
      maxLength: 254,
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => _validarCadastro(),
      autofillHints: const [AutofillHints.email],
      decoration: decoracao('E-mail de acesso', Icons.mail_outline_rounded),
      validator: (value) =>
          RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((value ?? '').trim())
              ? null
              : 'Informe um e-mail válido.',
    );

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.primaryBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.alternate),
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: theme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.person_add_alt_1_rounded,
                      color: theme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Text('Cadastrar colaboradora',
                        style: theme.titleLarge
                            .copyWith(fontWeight: FontWeight.w700))),
              ],
            ),
            const SizedBox(height: 8),
            Text('Crie um acesso individual para a equipe da sua franquia.',
                style: theme.bodyMedium.copyWith(color: theme.secondaryText)),
            const SizedBox(height: 20),
            LayoutBuilder(builder: (_, constraints) {
              if (constraints.maxWidth < 600) {
                return Column(children: [
                  nome,
                  const SizedBox(height: 16),
                  email,
                ]);
              }
              return Column(children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: nome),
                  const SizedBox(width: 16),
                  Expanded(child: email),
                ]),
              ]);
            }),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Permissões da colaboradora',
                      style: theme.bodyMedium
                          .copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(
                      'Acesso às telas de alunos, professores, turmas, aulas, módulos, chat, treinamentos, indicação, acesso e perfil.',
                      style: theme.bodyMedium),
                  const SizedBox(height: 8),
                  Row(children: [
                    Icon(Icons.lock_outline_rounded,
                        size: 18, color: theme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(
                            'Financeiro, faturamento e cobranças restritos.',
                            style: theme.bodyMedium
                                .copyWith(fontWeight: FontWeight.w600))),
                  ]),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
                'O sistema enviará automaticamente um e-mail com o link do Portal do Franqueado e uma senha provisória. No primeiro acesso, a colaboradora criará sua própria senha.',
                style: theme.bodySmall.copyWith(color: theme.secondaryText)),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _salvando ? null : _validarCadastro,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label:
                    Text(_salvando ? 'Cadastrando…' : 'Cadastrar colaboradora'),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 46),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
