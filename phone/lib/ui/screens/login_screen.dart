/// الدخول: اختيار المستخدم وإدخال الرمز السري.
library;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/kilim_band.dart';
import '../../core/i18n.dart';

/// شاشة الدخول: اختيار المستخدم ثم الرقم السري.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  List<User> _users = [];
  User? _selected;
  final _pinController = TextEditingController();
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    final users = await context.read<AppState>().users.all();
    if (!mounted) return;
    setState(() {
      _users = users;
      _selected = users.isNotEmpty ? users.first : null;
      _loading = false;
    });
  }

  Future<void> _submit() async {
    final user = _selected;
    if (user == null) return;
    final error = await context.read<AppState>().login(user.id, _pinController.text);
    if (!mounted) return;
    setState(() => _error = error);
    if (error == null) _pinController.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.bar,
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 32),
            const _Logo(),
            const SizedBox(height: 8),
            Text(
              L.tr('نظام نقاط البيع'),
              style: const TextStyle(color: Color(0xFFB7D3BD), fontSize: 13),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: context.gc.background,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                ),
                child: Column(
                  children: [
                    const ClipRRect(
                      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                      child: KilimBand(),
                    ),
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(L.tr('من أنت؟'),
                                      style: const TextStyle(
                                          fontSize: 16, fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 12),
                                  for (final user in _users)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: _UserTile(
                                        user: user,
                                        selected: user.id == _selected?.id,
                                        onTap: () => setState(() => _selected = user),
                                      ),
                                    ),
                                  const SizedBox(height: 16),
                                  TextField(
                                    controller: _pinController,
                                    keyboardType: TextInputType.number,
                                    obscureText: true,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 22, letterSpacing: 8),
                                    decoration: InputDecoration(labelText: L.tr('الرقم السري')),
                                    onSubmitted: (_) => _submit(),
                                  ),
                                  if (_error != null) ...[
                                    const SizedBox(height: 10),
                                    Text(_error!,
                                        style: const TextStyle(color: AppColors.danger)),
                                  ],
                                  const SizedBox(height: 16),
                                  FilledButton(
                                    onPressed: _submit,
                                    child: Text(L.tr('دخول')),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -0.06,
      child: Container(
        width: 74,
        height: 74,
        decoration: BoxDecoration(
          color: context.gc.gold,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(color: context.gc.barDark, offset: const Offset(0, 4)),
          ],
        ),
        alignment: Alignment.center,
        child: Text(
          'G',
          style: TextStyle(
            fontSize: 40,
            fontWeight: FontWeight.w900,
            color: context.gc.barDark,
          ),
        ),
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({required this.user, required this.selected, required this.onTap});

  final User user;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: selected ? context.gc.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? context.gc.bar : AppColors.line,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: selected ? context.gc.bar : AppColors.line,
              child: Text(
                user.name.characters.first,
                style: TextStyle(
                  color: selected ? Colors.white : AppColors.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(user.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(
              user.isAdmin ? L.tr('مدير') : L.tr('كاشير'),
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
