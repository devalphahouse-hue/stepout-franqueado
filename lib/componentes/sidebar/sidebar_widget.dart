import '/auth/supabase_auth/auth_util.dart';
import '/auth/franchise_permissions.dart';
import '/backend/api_requests/api_calls.dart';
import '/backend/schema/structs/index.dart';
import '/backend/supabase/supabase.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/flutter_flow/custom_functions.dart' as functions;
import '/index.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'sidebar_model.dart';
export 'sidebar_model.dart';

class SidebarWidget extends StatefulWidget {
  const SidebarWidget({
    super.key,
    required this.route,
  });

  final String? route;

  @override
  State<SidebarWidget> createState() => _SidebarWidgetState();
}

class _SidebarWidgetState extends State<SidebarWidget> {
  late SidebarModel _model;

  @override
  void setState(VoidCallback callback) {
    super.setState(callback);
    _model.onUpdate();
  }

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => SidebarModel());
    WidgetsBinding.instance.addPostFrameCallback((_) => safeSetState(() {}));
  }

  @override
  void dispose() {
    _model.maybeDispose();
    super.dispose();
  }

  TransitionInfo get _fadeTransition => const TransitionInfo(
        hasTransition: true,
        transitionType: PageTransitionType.fade,
        duration: Duration(milliseconds: 0),
      );

  void _push(String routeName) {
    context.pushNamed(
      routeName,
      extra: <String, dynamic>{
        '__transition_info__': _fadeTransition,
      },
    );
  }

  void _pushCalendario() {
    FFAppState().dataParamentroCalendario = getCurrentTimestamp;
    safeSetState(() {});
    FFAppState().ListaDiasCalendarioAulas = functions
        .gerarLista7Dias(getCurrentTimestamp)!
        .toList()
        .cast<DiaCalendarioAulasStruct>();
    safeSetState(() {});
    _push(CalendarioAulasWidget.routeName);
  }

  Future<void> _logout() async {
    GoRouter.of(context).prepareAuthEvent();
    await authManager.signOut();
    GoRouter.of(context).clearRedirectLocation();
    if (!context.mounted) return;
    context.goNamedAuth(LoginWidget.routeName, context.mounted);
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final route = widget.route;
    final isCompact = MediaQuery.sizeOf(context).width < kBreakpointSmall;

    return Container(
      width: 240.0,
      height: MediaQuery.sizeOf(context).height,
      decoration: BoxDecoration(
        color: theme.primaryBackground,
        border: Border(
          right: BorderSide(color: theme.alternate, width: 1.0),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14.0, 24.0, 14.0, 14.0),
        child: Column(
          mainAxisSize: MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 24.0),
              child: Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12.0),
                  child: Image.asset(
                    'assets/images/Logo.png',
                    height: isCompact ? 56.0 : 76.0,
                    fit: BoxFit.fitHeight,
                  ),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SidebarItem(
                      icon: Icons.dashboard_rounded,
                      label: 'Dashboard',
                      active: route == 'Dashboard',
                      onTap: () => _push(DashboardWidget.routeName),
                    ),
                    _SidebarItem(
                      icon: Icons.person_rounded,
                      label: 'Alunos',
                      active: route == 'Aluno',
                      onTap: () => _push(ListaAlunosWidget.routeName),
                    ),
                    _SidebarItem(
                      icon: Icons.school_rounded,
                      label: 'Professores',
                      active: route == 'Professor',
                      onTap: () => _push(ListaProfessoresWidget.routeName),
                    ),
                    _SidebarItem(
                      icon: Icons.groups_rounded,
                      label: 'Turmas',
                      active: route == 'Turma',
                      onTap: () => _push(ListaTurmasWidget.routeName),
                    ),
                    _SidebarItem(
                      icon: Icons.calendar_month_rounded,
                      label: 'Calendário de Aulas',
                      active: route == 'Aulas',
                      onTap: _pushCalendario,
                    ),
                    _SidebarItem(
                      icon: Icons.view_list_rounded,
                      label: 'Módulos',
                      active: route == 'Modulos',
                      onTap: () => _push(ModulosWidget.routeName),
                    ),
                    _SidebarItem(
                      icon: Icons.chat_rounded,
                      label: 'Chat',
                      active: route == 'Chat',
                      onTap: () => _push(ChatWidget.routeName),
                      iconBadge: const _ChatBadge(),
                    ),
                    if (!isFranchiseCollaborator) _SidebarItem(
                      icon: Icons.attach_money_rounded,
                      label: 'Financeiro',
                      active: route == 'Financeiro',
                      onTap: () => _push(FinanceiroWidget.routeName),
                    ),
                    _SidebarItem(
                      icon: Icons.cast_for_education_rounded,
                      label: 'Treinamentos',
                      active: route == 'Treinamentos',
                      onTap: () => _push(TreinamentosWidget.routeName),
                    ),
                    _SidebarItem(
                      icon: Icons.share_rounded,
                      label: 'Indicação',
                      active: route == 'Indicacao',
                      onTap: () => _push(IndicacoesWidget.routeName),
                    ),
                    _SidebarItem(
                      icon: Icons.vpn_key_rounded,
                      label: 'Acesso',
                      active: route == 'Acesso',
                      onTap: () => _push(AcessoWidget.routeName),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              child: Divider(
                height: 1.0,
                thickness: 1.0,
                color: theme.alternate,
              ),
            ),
            _SidebarItem(
              icon: Icons.account_circle_rounded,
              label: 'Perfil',
              active: route == 'Perfil',
              onTap: () => _push(PerfilWidget.routeName),
            ),
            _SidebarItem(
              icon: Icons.logout_rounded,
              label: 'Logout',
              active: false,
              destructive: true,
              onTap: _logout,
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatBadge extends StatefulWidget {
  const _ChatBadge();

  @override
  State<_ChatBadge> createState() => _ChatBadgeState();
}

class _ChatBadgeState extends State<_ChatBadge> {
  late Future<List<String>> _chatIdsFuture;

  @override
  void initState() {
    super.initState();
    _chatIdsFuture = _loadChatIds();
  }

  Future<List<String>> _loadChatIds() async {
    final res = await SupabaseGroup.listaChatsAbertosCall.call(
      pUserId: currentUserUid,
      token: currentJwtToken,
    );
    final body = res.jsonBody;
    if (body is! List) return const [];
    final ids = <String>{};
    for (final item in body) {
      if (item is Map) {
        final cid = item['chat_id']?.toString();
        if (cid != null && cid.isNotEmpty) ids.add(cid);
      }
    }
    return ids.toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return FutureBuilder<List<String>>(
      future: _chatIdsFuture,
      builder: (context, idsSnapshot) {
        final chatIds = idsSnapshot.data ?? const <String>[];
        if (chatIds.isEmpty) return const SizedBox.shrink();
        return StreamBuilder<List<MensagensChatsRow>>(
          stream: SupaFlow.client
              .from('mensagens_chats')
              .stream(primaryKey: ['id'])
              .inFilter('chat_id', chatIds)
              .map((list) => list
                  .where((item) =>
                      item['sender_id'] != currentUserUid &&
                      item['lida'] != true)
                  .map((item) => MensagensChatsRow(item))
                  .toList()),
          builder: (context, snapshot) {
            final unread = snapshot.data?.length ?? 0;
            if (unread == 0) return const SizedBox.shrink();
            final label = unread > 99 ? '99+' : unread.toString();
            return Positioned(
              right: -6,
              top: -6,
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 5.0, vertical: 2.0),
                decoration: BoxDecoration(
                  color: theme.error,
                  borderRadius: BorderRadius.circular(999.0),
                  border:
                      Border.all(color: theme.primaryBackground, width: 1.5),
                ),
                constraints: const BoxConstraints(
                  minWidth: 18.0,
                  minHeight: 18.0,
                ),
                alignment: Alignment.center,
                child: Text(
                  label,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10.0,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.destructive = false,
    this.iconBadge,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool destructive;
  final Widget? iconBadge;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    final accent = widget.destructive ? theme.error : theme.primary;
    final isActive = widget.active;
    final isHighlighted = isActive || _hovered || _pressed;

    final bgColor = isActive
        ? accent.withValues(alpha: 0.12)
        : (_hovered ? accent.withValues(alpha: 0.06) : Colors.transparent);
    final iconColor = isHighlighted ? accent : theme.secondaryText;
    final textColor = isHighlighted ? accent : theme.primaryText;
    final fontWeight = isActive ? FontWeight.w700 : FontWeight.w500;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10.0),
          child: InkWell(
            onTap: widget.onTap,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            borderRadius: BorderRadius.circular(10.0),
            splashColor: accent.withValues(alpha: 0.12),
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              padding: const EdgeInsetsDirectional.fromSTEB(
                  9.0, 10.0, 12.0, 10.0),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(10.0),
                border: Border(
                  left: BorderSide(
                    color: isActive ? accent : Colors.transparent,
                    width: 3.0,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 22.0,
                    height: 22.0,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        Icon(widget.icon, color: iconColor, size: 22.0),
                        if (widget.iconBadge != null) widget.iconBadge!,
                      ],
                    ),
                  ),
                  const SizedBox(width: 12.0),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodyLarge.override(
                        font: GoogleFonts.inter(fontWeight: fontWeight),
                        fontSize: 14.0,
                        fontWeight: fontWeight,
                        color: textColor,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
