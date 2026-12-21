import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';

/// "Who's signing in?" — shown when several members share one login (a group
/// email) and this device doesn't know which of them is using it.
class ProfilePickerScreen extends StatefulWidget {
  const ProfilePickerScreen({super.key});

  @override
  State<ProfilePickerScreen> createState() => _ProfilePickerScreenState();
}

class _ProfilePickerScreenState extends State<ProfilePickerScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prov = context.watch<AppProvider>();
    final choices = prov.profileChoices;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('👥', style: TextStyle(fontSize: 40)),
                  SizedBox(height: 8),
                  Text('מי נכנס?',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: AppColors.textPrimary)),
                  SizedBox(height: 4),
                  Text('כמה חברים משתמשים באימייל הזה — בחר את שמך',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  SizedBox(height: 16),
                  for (final m in choices) ...[
                    _profileTile(m, () => _run(() => prov.chooseProfile(m))),
                    SizedBox(height: 8),
                  ],
                  SizedBox(height: 4),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: _busy ? null : () => _run(prov.profileNotListed),
                      child: Text('➕ אני לא ברשימה'),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => _run(prov.signOut),
                    child: Text('🚪 התנתק', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _profileTile(Member m, VoidCallback onTap) {
    return Material(
      color: AppColors.surface2,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: m.color,
              child: Text(m.name.isNotEmpty ? m.name[0] : '?',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
            ),
            SizedBox(width: 10),
            Expanded(
              child: Text(m.name,
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: AppColors.textPrimary)),
            ),
            Text(m.typeLabel, style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          ]),
        ),
      ),
    );
  }
}
