import 'package:flutter/material.dart';
import 'dart:convert';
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
  final _senha = TextEditingController();
  final _confirmacao = TextEditingController();
  bool _ocultarSenha = true;
  bool _salvando = false;

  @override
  void dispose() {
    _nome.dispose();
    _email.dispose();
    _senha.dispose();
    _confirmacao.dispose();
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
          'password': _senha.text,
        },
      );
      if (response.data is Map && response.data['success'] == true) {
        mensagem = response.data['existing'] == true
            ? 'Este e-mail já tem acesso como colaboradora. A senha existente foi mantida.'
            : 'Colaboradora cadastrada. Ela já pode entrar no Portal do Franqueado.';
        _nome.clear();
        _email.clear();
        _senha.clear();
        _confirmacao.clear();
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
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.email],
      decoration: decoracao('E-mail de acesso', Icons.mail_outline_rounded),
      validator: (value) =>
          RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((value ?? '').trim())
              ? null
              : 'Informe um e-mail válido.',
    );
    final senha = TextFormField(
      enabled: !_salvando,
      controller: _senha,
      obscureText: _ocultarSenha,
      enableSuggestions: false,
      autocorrect: false,
      textInputAction: TextInputAction.next,
      decoration:
          decoracao('Senha inicial', Icons.lock_outline_rounded).copyWith(
        helperText: 'Use pelo menos 12 caracteres.',
        suffixIcon: IconButton(
          tooltip: _ocultarSenha ? 'Mostrar senha' : 'Ocultar senha',
          onPressed: () => setState(() => _ocultarSenha = !_ocultarSenha),
          icon: Icon(_ocultarSenha
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined),
        ),
      ),
      validator: (value) {
        if ((value ?? '').length < 12) {
          return 'Use pelo menos 12 caracteres.';
        }
        if (utf8.encode(value!).length > 72) {
          return 'Use uma senha de até 72 bytes.';
        }
        return null;
      },
    );
    final confirmar = TextFormField(
      enabled: !_salvando,
      controller: _confirmacao,
      obscureText: _ocultarSenha,
      enableSuggestions: false,
      autocorrect: false,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => _validarCadastro(),
      decoration:
          decoracao('Confirmar senha inicial', Icons.lock_outline_rounded),
      validator: (value) => (value ?? '').isEmpty || value != _senha.text
          ? 'As senhas devem ser iguais.'
          : null,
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
                  const SizedBox(height: 16),
                  senha,
                  const SizedBox(height: 16),
                  confirmar,
                ]);
              }
              return Column(children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: nome),
                  const SizedBox(width: 16),
                  Expanded(child: email),
                ]),
                const SizedBox(height: 16),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: senha),
                  const SizedBox(width: 16),
                  Expanded(child: confirmar),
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
                'A colaboradora entra pelo mesmo Portal do Franqueado, com o e-mail e a senha cadastrados.',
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
