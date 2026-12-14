import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../auth/auth_models.dart';
import '../auth/inline_auth_service.dart';
import '../theme.dart';
import 'footer.dart';

/// Client-rendered registration screen. mercadomio renders the form; the
/// fields come from UserBrew's attribute schema (so adding a signup field in
/// the blueprint automatically changes the form). Submitting creates the
/// account and links the social identity.
class EnrollmentScreen extends StatefulWidget {
  const EnrollmentScreen({super.key});

  @override
  State<EnrollmentScreen> createState() => _EnrollmentScreenState();
}

class _EnrollmentScreenState extends State<EnrollmentScreen> {
  final _auth = Get.find<InlineAuthService>();
  final Map<String, TextEditingController> _controllers = {};
  bool _accepted = true;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  EnrollmentSession? get _session => _auth.pendingEnrollment;

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final colorScheme = Theme.of(context).colorScheme;
    if (session == null) return _buildNoSession(colorScheme);

    // Lazily create controllers prefilled from the server's prefill values.
    for (final field in session.fields) {
      if (_controllers.containsKey(field.name)) continue;
      if (_isTextLike(field.type)) {
        _controllers[field.name] =
            TextEditingController(text: field.value ?? '');
      }
    }

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLow,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildBrandHeader(colorScheme),
                const SizedBox(height: 32),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: _buildCard(context, colorScheme, session),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: const Footer(),
    );
  }

  Widget _buildNoSession(ColorScheme colorScheme) {
    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLow,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildBrandHeader(colorScheme),
                const SizedBox(height: 32),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 40, vertical: 32),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                      border: Border.all(color: colorScheme.outlineVariant),
                      boxShadow: AppTheme.softShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Nada que registrar',
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.onSurface,
                                  ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'La inscripción solo está disponible después de un '
                          'inicio de sesión con Google. Vuelve para crear una '
                          'cuenta o iniciar sesión.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: () => Get.back(),
                          child: const Text('Volver'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: const Footer(),
    );
  }

  Widget _buildBrandHeader(ColorScheme colorScheme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Image.asset(
          'assets/images/logo.png',
          width: 48,
          height: 48,
          fit: BoxFit.contain,
        ),
        const SizedBox(width: 12),
        Text(
          'Mercadomio',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 30,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.5,
            color: colorScheme.primary,
          ),
        ),
      ],
    );
  }

  Widget _buildCard(BuildContext context, ColorScheme colorScheme,
      EnrollmentSession session) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        border: Border.all(color: colorScheme.outlineVariant),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Crear cuenta',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            session.identity.label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            'Regístrate con ${session.identity.provider}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 24),
          ..._buildFields(colorScheme, session.fields),
          const SizedBox(height: 16),
          Row(
            children: [
              Checkbox(
                value: _accepted,
                onChanged: (_) {
                  if (!_auth.isBusy) setState(() => _accepted = !_accepted);
                },
                activeColor: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Acepto los Términos y Condiciones y la Política de Privacidad',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (!_auth.isBusy && _accepted) _submit();
            },
            child: _auth.isBusy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Crear cuenta'),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: _auth.isBusy ? null : _auth.backToLogin,
            child: const Text('Ya tienes cuenta? Inicia sesión'),
          ),
          if (_auth.error != null) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _auth.error!,
                style: TextStyle(color: colorScheme.onError, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildFields(ColorScheme colorScheme,
      List<EnrollmentField> fields) {
    return fields.map((field) {
      final controller = _controllers[field.name];
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              field.label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: controller,
              enabled: !_auth.isBusy,
              keyboardType: _keyboardType(field.type),
              autofillHints: _autofillHints(field.name),
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                hintText: field.value == null || field.value!.isEmpty
                    ? 'Ingresa ${field.label.toLowerCase()}'
                    : null,
                filled: true,
                fillColor: colorScheme.surfaceContainerLowest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                  borderSide:
                      BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
            ),
          ],
        ),
      );
    }).toList();
  }

  Future<void> _submit() async {
    final session = _session;
    if (session == null) return;
    final values = <String, String>{};
    for (final field in session.fields) {
      final controller = _controllers[field.name];
      final value = controller?.text.trim() ?? field.value ?? '';
      if (field.required && value.isEmpty) {
        Get.snackbar(
          'Campo requerido',
          'Completa ${field.label}',
          snackPosition: SnackPosition.TOP,
          backgroundColor: Get.theme.colorScheme.error,
          colorText: Get.theme.colorScheme.onError,
        );
        return;
      }
      values[field.name] = value;
    }
    // Include the social identity email so UserBrew links the account.
    values['email'] = session.identity.email;
    await _auth.submitEnrollment(values);
  }

  TextInputType _keyboardType(String type) {
    switch (type) {
      case 'email':
        return TextInputType.emailAddress;
      case 'tel':
        return TextInputType.phone;
      case 'number':
        return TextInputType.number;
      default:
        return TextInputType.text;
    }
  }

  Iterable<String>? _autofillHints(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('email')) return const [AutofillHints.email];
    if (lower.contains('name') || lower.contains('nombre')) {
      return const [AutofillHints.name];
    }
    if (lower.contains('phone') || lower.contains('tel')) {
      return const [AutofillHints.telephoneNumber];
    }
    return null;
  }

  bool _isTextLike(String type) {
    return type == 'text' || type == 'email' || type == 'tel' ||
        type == 'name' || type == 'password';
  }
}
