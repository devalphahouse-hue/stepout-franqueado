import 'dart:async';
import 'package:flutter/material.dart';
import '/backend/supabase/supabase.dart';
import '/flutter_flow/flutter_flow_theme.dart';

/// Requires a personal password after the first confirmed purchase.
/// State is verified on the server; no password is stored on the device.
class PurchaseFirstAccessGate extends StatefulWidget {
  const PurchaseFirstAccessGate({super.key, required this.child});
  final Widget child;

  @override
  State<PurchaseFirstAccessGate> createState() =>
      _PurchaseFirstAccessGateState();
}

class _PurchaseFirstAccessGateState extends State<PurchaseFirstAccessGate>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  StreamSubscription<AuthState>? _auth;
  Timer? _timer;
  bool _loading = true;
  bool _required = false;
  bool _ready = false;
  bool _saving = false;
  bool _obscure = true;
  String? _error;
  String? _checkedUser;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _auth = SupaFlow.client.auth.onAuthStateChange.listen((_) => _refresh());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (!mounted || _saving) return;
    final generation = ++_generation;
    final userId = SupaFlow.client.auth.currentUser?.id;
    if (userId == null) {
      setState(() {
        _loading = false;
        _required = false;
        _error = null;
        _checkedUser = null;
      });
      return;
    }
    if (_checkedUser != userId) setState(() => _loading = true);
    try {
      final result = await SupaFlow.client.functions.invoke(
        'purchase-access',
        method: HttpMethod.get,
      );
      if (!mounted || generation != _generation) return;
      if (result.status != 200 ||
          result.data is! Map ||
          result.data['required'] is! bool) {
        throw StateError('Access verification failed');
      }
      setState(() {
        _checkedUser = userId;
        _loading = false;
        _required = result.data['required'] == true;
        _ready = result.data['ready'] == true;
        _error = null;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error =
            'Não foi possível verificar seu primeiro acesso. Confira sua conexão e tente novamente.';
      });
    }
  }

  String? _validatePassword(String? value) {
    final password = value ?? '';
    if (password.length < 8 ||
        password.length > 128 ||
        !RegExp(r'[A-Z]').hasMatch(password) ||
        !RegExp(r'[a-z]').hasMatch(password) ||
        !RegExp(r'\d').hasMatch(password) ||
        !RegExp(r'[^a-zA-Z0-9\s]').hasMatch(password)) {
      return 'Use 8 a 128 caracteres, com maiúscula, minúscula, número e símbolo.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    ++_generation;
    try {
      final response = await SupaFlow.client.functions.invoke(
        'purchase-access',
        body: {'password': _password.text},
      );
      if (response.status != 200 ||
          response.data is! Map ||
          response.data['success'] != true) {
        throw StateError('Password change not confirmed');
      }
      _password.clear();
      _confirmation.clear();
      if (!mounted) return;
      setState(() {
        _required = false;
        _saving = false;
        _error = null;
      });
      await _refresh();
    } on FunctionException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.details is Map && error.details['error'] is String
            ? error.details['error'] as String
            : 'Não foi possível alterar sua senha. Tente novamente.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Não foi possível alterar sua senha. Tente novamente.';
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth?.cancel();
    _timer?.cancel();
    _password.clear();
    _confirmation.clear();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loading && !_required && _error == null) return widget.child;
    final theme = FlutterFlowTheme.of(context);
    return Scaffold(
      backgroundColor: theme.secondaryBackground,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                elevation: 0,
                color: theme.primaryBackground,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : Form(
                          key: _formKey,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Icon(
                                Icons.lock_outline_rounded,
                                size: 40,
                                color: theme.primary,
                              ),
                              const SizedBox(height: 20),
                              Text(
                                _required
                                    ? 'Crie sua senha'
                                    : 'Verifique sua conexão',
                                style: theme.headlineSmall,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              if (_required && !_ready)
                                Text(
                                  'Estamos preparando seu acesso. Aguarde alguns instantes e tente novamente.',
                                  style: theme.bodyMedium,
                                ),
                              if (_required && _ready) ...[
                                Text(
                                  'Para continuar, substitua a senha provisória por uma senha pessoal.',
                                  style: theme.bodyMedium,
                                ),
                                const SizedBox(height: 20),
                                TextFormField(
                                  controller: _password,
                                  obscureText: _obscure,
                                  enabled: !_saving,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  autofillHints: const [
                                    AutofillHints.newPassword,
                                  ],
                                  validator: _validatePassword,
                                  decoration: InputDecoration(
                                    labelText: 'Nova senha',
                                    helperText:
                                        'Maiúscula, minúscula, número e símbolo. Mínimo 8 caracteres.',
                                    helperMaxLines: 2,
                                    errorMaxLines: 3,
                                    border: const OutlineInputBorder(),
                                    suffixIcon: IconButton(
                                      tooltip: _obscure
                                          ? 'Mostrar senha'
                                          : 'Ocultar senha',
                                      onPressed: () =>
                                          setState(() => _obscure = !_obscure),
                                      icon: Icon(
                                        _obscure
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                TextFormField(
                                  controller: _confirmation,
                                  obscureText: _obscure,
                                  enabled: !_saving,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  validator: (value) => value == _password.text
                                      ? null
                                      : 'As senhas não coincidem.',
                                  onFieldSubmitted: (_) => _save(),
                                  decoration: const InputDecoration(
                                    labelText: 'Confirmar nova senha',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ],
                              if (_error != null) ...[
                                const SizedBox(height: 16),
                                Text(
                                  _error!,
                                  style: theme.bodyMedium.copyWith(
                                    color: theme.error,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 20),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _saving
                                    ? null
                                    : (_required && _ready ? _save : _refresh),
                                child: Text(
                                  _saving
                                      ? 'Salvando…'
                                      : (_required && _ready
                                            ? 'Salvar senha e continuar'
                                            : 'Tentar novamente'),
                                ),
                              ),
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : () async {
                                        await SupaFlow.client.auth.signOut();
                                      },
                                child: const Text('Sair'),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
