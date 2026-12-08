import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

const checkoutTeal = Color(0xFF0B5754);

class CheckoutEntrance extends StatelessWidget {
  const CheckoutEntrance({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 550),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
            offset: Offset(0, 18 * (1 - value)), child: child),
      ),
    );
  }
}

class CheckoutHeader extends StatelessWidget {
  const CheckoutHeader(
      {super.key,
      required this.installments,
      required this.installmentAmount,
      required this.total,
      required this.onSelectCard});
  final int installments;
  final double installmentAmount;
  final double total;
  final VoidCallback onSelectCard;

  @override
  Widget build(BuildContext context) {
    final currency =
        NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$', decimalDigits: 2);
    final text = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
                color: checkoutTeal, borderRadius: BorderRadius.circular(13)),
            child: const Icon(Icons.school_outlined,
                color: Colors.white, size: 21)),
        const SizedBox(width: 10),
        const Text('STEP OUT',
            style: TextStyle(
                fontSize: 15,
                letterSpacing: 2,
                fontWeight: FontWeight.w800,
                color: checkoutTeal)),
        const Spacer(),
        const Icon(Icons.lock_outline_rounded,
            size: 15, color: Color(0xFF6C7E80)),
        const SizedBox(width: 5),
        const Text('Pagamento',
            maxLines: 1,
            style: TextStyle(fontSize: 12, color: Color(0xFF6C7E80))),
      ]),
      const SizedBox(height: 30),
      const Row(children: [
        Icon(Icons.check_circle_rounded, size: 17, color: checkoutTeal),
        SizedBox(width: 6),
        Text('Cadastro',
            style: TextStyle(fontSize: 12, color: Color(0xFF67797A))),
        Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Icon(Icons.chevron_right_rounded,
                size: 17, color: Color(0xFFA4B4B4))),
        Text('02',
            style: TextStyle(
                color: checkoutTeal,
                fontSize: 12,
                fontWeight: FontWeight.w800)),
        SizedBox(width: 6),
        Text('Pagamento',
            style: TextStyle(
                color: checkoutTeal,
                fontSize: 12,
                fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 16),
      Text('Finalize sua contratação',
          style: text.headlineMedium?.copyWith(
              fontSize: 30,
              letterSpacing: -1,
              height: 1.15,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF213536))),
      const SizedBox(height: 10),
      const Text(
          'Confira o resumo e preencha os dados para concluir o pagamento.',
          style:
              TextStyle(fontSize: 14, height: 1.55, color: Color(0xFF697B7D))),
      const SizedBox(height: 24),
      Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
            gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF126B65), Color(0xFF083E40)]),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                  color: checkoutTeal.withValues(alpha: .12),
                  blurRadius: 24,
                  offset: const Offset(0, 10))
            ]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.receipt_long_rounded,
                size: 18, color: Color(0xFFBADEDA)),
            SizedBox(width: 8),
            Text('RESUMO DO PAGAMENTO',
                style: TextStyle(
                    color: Color(0xFFBADEDA),
                    fontSize: 11,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700))
          ]),
          const SizedBox(height: 18),
          Text('$installments× de ${currency.format(installmentAmount)}',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.8)),
          const SizedBox(height: 7),
          Text('Valor total: ${currency.format(total)}',
              style: const TextStyle(color: Color(0xFFC7E2DF), fontSize: 13)),
        ]),
      ),
      const SizedBox(height: 24),
      const Text('Forma de pagamento',
          style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF213536))),
      const SizedBox(height: 12),
      _CardMethod(onTap: onSelectCard),
      const SizedBox(height: 18),
    ]);
  }
}

class _CardMethod extends StatefulWidget {
  const _CardMethod({required this.onTap});
  final VoidCallback onTap;
  @override
  State<_CardMethod> createState() => _CardMethodState();
}

class _CardMethodState extends State<_CardMethod> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedContainer(
          duration: Duration(
              milliseconds: MediaQuery.of(context).disableAnimations ? 0 : 180),
          decoration: BoxDecoration(
              color: _hover ? const Color(0xFFE2F0ED) : const Color(0xFFEDF5F3),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: checkoutTeal.withValues(alpha: .5))),
          child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: widget.onTap,
                borderRadius: BorderRadius.circular(16),
                child: const Padding(
                    padding: EdgeInsets.all(17),
                    child: Row(children: [
                      Icon(Icons.credit_card_rounded,
                          color: checkoutTeal, size: 25),
                      SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text('Cartão de crédito',
                                style: TextStyle(
                                    color: checkoutTeal,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            SizedBox(height: 3),
                            Text('Preencha os dados abaixo',
                                style: TextStyle(
                                    color: Color(0xFF647E7A), fontSize: 12))
                          ])),
                      SizedBox(width: 8),
                      Icon(Icons.check_circle_rounded,
                          color: checkoutTeal, size: 22),
                    ])),
              )),
        ),
      );
}

InputDecoration checkoutInputDecoration(
    BuildContext context, String hint, IconData icon) {
  final radius = BorderRadius.circular(13);
  final compact = const ['MM', 'AAAA', 'CVV'].contains(hint);
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Color(0xFF9AA9AC), fontSize: 14),
    prefixIcon:
        compact ? null : Icon(icon, color: const Color(0xFF819794), size: 19),
    filled: true,
    fillColor: const Color(0xFFF6F8F9),
    contentPadding:
        EdgeInsets.symmetric(horizontal: compact ? 8 : 16, vertical: 18),
    enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Color(0xFFE3EAEA))),
    focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: checkoutTeal, width: 1.5)),
    errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: Theme.of(context).colorScheme.error)),
    focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide:
            BorderSide(color: Theme.of(context).colorScheme.error, width: 1.5)),
  );
}
