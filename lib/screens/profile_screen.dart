import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:login_firebase/api/api_service.dart';
import 'package:login_firebase/models/user_profile.dart';
import 'package:login_firebase/theme/app_theme.dart';

/// Halaman ubah profil → PUT /api/me
class ProfileScreen extends StatefulWidget {
  final UserProfile profile;

  const ProfileScreen({super.key, required this.profile});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile.name);
  late final _nim = TextEditingController(text: widget.profile.nim);
  late final _prodi = TextEditingController(text: widget.profile.prodi);
  late final _angkatan =
      TextEditingController(text: widget.profile.angkatan?.toString());
  late final _phone = TextEditingController(text: widget.profile.phone);

  bool _saving = false;
  String? _error;
  Map<String, String> _serverErrors = {};

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _saving = true;
      _error = null;
      _serverErrors = {};
    });
    try {
      final updated = await ApiService.updateProfile(
        name: _name.text.trim(),
        nim: _nim.text.trim(),
        prodi: _prodi.text.trim(),
        angkatan: int.tryParse(_angkatan.text.trim()),
        phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil berhasil disimpan')),
      );
      Navigator.pop(context, updated);
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        _serverErrors = e.fieldErrors;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _nim, _prodi, _angkatan, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Wajib diisi' : null;

  InputDecoration _inputDeco(String label, IconData icon, {String? errorText}) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, size: 20),
      errorText: errorText,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    return Scaffold(
      appBar: AppBar(title: const Text('Profil Saya')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            const SectionLabel('Akun'),
            DCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  Icon(Icons.alternate_email_rounded, size: 18, color: c.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.profile.email,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ),
                  Icon(Icons.lock_rounded, size: 16, color: c.faint),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.dangerSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline_rounded,
                        color: c.danger, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _error!,
                        style: TextStyle(fontSize: 13, color: c.danger),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            const SectionLabel('Data Mahasiswa'),
            TextFormField(
              controller: _name,
              style: TextStyle(color: c.ink),
              decoration: _inputDeco(
                'Nama lengkap',
                Icons.person_rounded,
                errorText: _serverErrors['name'],
              ),
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nim,
              style: TextStyle(color: c.ink),
              decoration: _inputDeco(
                'NIM',
                Icons.badge_rounded,
                errorText: _serverErrors['nim'],
              ),
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _prodi,
              style: TextStyle(color: c.ink),
              decoration: _inputDeco(
                'Program Studi',
                Icons.school_rounded,
                errorText: _serverErrors['prodi'],
              ),
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _angkatan,
              keyboardType: TextInputType.number,
              style: TextStyle(color: c.ink),
              decoration: _inputDeco(
                'Angkatan (contoh: 2024)',
                Icons.calendar_month_rounded,
                errorText: _serverErrors['angkatan'],
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              style: TextStyle(color: c.ink),
              decoration: _inputDeco(
                'No. HP',
                Icons.phone_rounded,
                errorText: _serverErrors['phone'],
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                disabledBackgroundColor: c.accent.withValues(alpha: 0.6),
                disabledForegroundColor: Colors.white,
              ),
              icon: _saving
                  ? const CupertinoActivityIndicator(
                      radius: 10,
                      color: Colors.white,
                    )
                  : const Icon(Icons.check_rounded, size: 20),
              label: Text(_saving ? 'Menyimpan...' : 'Simpan Perubahan'),
            ),
          ],
        ),
      ),
    );
  }
}
