import 'package:flutter/material.dart';
import 'package:login_firebase/api/api_service.dart';
import 'package:login_firebase/models/user_profile.dart';

/// Halaman ubah profil → PUT /api/me
class ProfileScreen extends StatefulWidget {
  final UserProfile profile;

  const ProfileScreen({super.key, required this.profile});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const _bg = Color(0xFFF6F7FB);
  static const _surface = Color(0xFFFFFFFF);
  static const _border = Color(0xFFE2E8F0);
  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _accent = Color(0xFF2563EB);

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
        const SnackBar(
          content: Text('Profil berhasil disimpan'),
          behavior: SnackBarBehavior.floating,
        ),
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
      prefixIcon: Icon(icon, size: 20, color: _muted),
      filled: true,
      fillColor: _surface,
      errorText: errorText,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _accent, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: _border),
        ),
        title: const Text(
          'Profil Saya',
          style: TextStyle(
            color: _ink,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: _surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.email_outlined, size: 18, color: _muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.profile.email,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: _ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        color: Color(0xFFDC2626), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              decoration: _inputDeco(
                'Nama lengkap',
                Icons.person_outline_rounded,
                errorText: _serverErrors['name'],
              ),
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nim,
              decoration: _inputDeco(
                'NIM',
                Icons.badge_outlined,
                errorText: _serverErrors['nim'],
              ),
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _prodi,
              decoration: _inputDeco(
                'Program Studi',
                Icons.school_outlined,
                errorText: _serverErrors['prodi'],
              ),
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _angkatan,
              keyboardType: TextInputType.number,
              decoration: _inputDeco(
                'Angkatan (contoh: 2024)',
                Icons.calendar_today_outlined,
                errorText: _serverErrors['angkatan'],
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: _inputDeco(
                'No. HP',
                Icons.phone_outlined,
                errorText: _serverErrors['phone'],
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 50,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_rounded, size: 20),
                label: Text(
                  _saving ? 'Menyimpan...' : 'Simpan Perubahan',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: _accent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
