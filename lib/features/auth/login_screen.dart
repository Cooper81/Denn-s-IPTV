import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_logo.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/glass.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../../data/xtream/xtream_credentials.dart';
import '../../data/xtream/xtream_exception.dart';

/// Neues Profil anlegen oder, mit [profile], ein vorhandenes bearbeiten.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.profile});

  final Profile? profile;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile?.name);
  late final _server = TextEditingController(text: widget.profile?.serverUrl);
  late final _username = TextEditingController(text: widget.profile?.username);
  final _password = TextEditingController();
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  bool get _isNew => widget.profile == null;

  @override
  void dispose() {
    _name.dispose();
    _server.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final repository = ref.read(profileRepositoryProvider);
    String? error;
    try {
      final profile = widget.profile;
      // Beim Bearbeiten bleibt ein leeres Passwortfeld ohne Wirkung.
      final password = profile != null && _password.text.isEmpty
          ? (await repository.credentialsOf(profile)).password
          : _password.text;
      final credentials = XtreamCredentials.fromInput(
        serverUrl: _server.text,
        username: _username.text,
        password: password,
      );
      if (profile == null) {
        await repository.add(name: _name.text, credentials: credentials);
      } else {
        await repository.update(
          profile,
          name: _name.text,
          credentials: credentials,
        );
      }
    } on XtreamException catch (exception) {
      error = exception.message;
    } catch (_) {
      error = 'Das Profil konnte auf diesem Gerät nicht gespeichert werden.';
    }
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
    } else if (_isNew) {
      // Das neue Profil ist aktiv, darunter liegt jetzt das Dashboard.
      Navigator.popUntil(context, (route) => route.isFirst);
    } else {
      Navigator.pop(context);
    }
  }

  static String? _required(String? value) =>
      (value ?? '').trim().isEmpty ? 'Bitte ausfüllen' : null;

  static String? _validServer(String? value) {
    if (_required(value) case final error?) return error;
    try {
      XtreamCredentials.normalizeServerUrl(value!);
      return null;
    } on XtreamException catch (exception) {
      return exception.message;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: _isNew ? 'Anmelden' : 'Profil bearbeiten',
      child: Center(
        child: SingleChildScrollView(
          // Platz für Fokusrahmen und Schein, sonst würden sie abgeschnitten.
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final form = ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: GlassPanel(
                  borderRadius: const BorderRadius.all(Radius.circular(24)),
                  outline: AppGradients.outlineBrand,
                  padding: const EdgeInsets.all(24),
                  child: _buildForm(),
                ),
              );
              if (constraints.maxWidth < 760) return Center(child: form);
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Flexible(child: _Welcome()),
                  const SizedBox(width: 56),
                  Flexible(child: form),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildForm() => Form(
    key: _form,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Xtream Codes Login',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Gib die Zugangsdaten deines Anbieters ein.',
          style: TextStyle(color: AppColors.textMuted),
        ),
        const SizedBox(height: 20),
        AppTextField(
          icon: Icons.label_outline_rounded,
          controller: _name,
          label: 'Profilname',
          hint: 'z. B. Wohnzimmer',
          autofocus: true,
        ),
        const SizedBox(height: 12),
        AppTextField(
          icon: Icons.dns_outlined,
          controller: _server,
          label: 'Server-URL',
          hint: 'http://server.de:8080',
          keyboardType: TextInputType.url,
          validator: _validServer,
        ),
        const SizedBox(height: 12),
        AppTextField(
          icon: Icons.person_outline_rounded,
          controller: _username,
          label: 'Benutzername',
          validator: _required,
        ),
        const SizedBox(height: 12),
        AppTextField(
          icon: Icons.lock_outline_rounded,
          controller: _password,
          label: 'Passwort',
          hint: _isNew ? null : 'Unverändert lassen',
          obscure: !_showPassword,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.done,
          validator: _isNew ? _required : null,
          onSubmitted: _submit,
        ),
        const SizedBox(height: 4),
        // Eigene Zeile statt Symbol neben dem Feld: So führt "Runter" auf der
        // Fernbedienung eindeutig durch das Formular.
        Align(
          alignment: Alignment.centerLeft,
          child: FocusCard(
            color: Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(10)),
            onTap: () => setState(() => _showPassword = !_showPassword),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _showPassword
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                    size: 20,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _showPassword ? 'Passwort verbergen' : 'Passwort zeigen',
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_error case final error?) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppColors.error,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    error,
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        AppButton(
          label: _busy
              ? 'Verbinde …'
              : _isNew
              ? 'Anmelden'
              : 'Speichern',
          primary: true,
          icon: _busy ? null : Icons.login_rounded,
          busy: _busy,
          onPressed: _submit,
        ),
      ],
    ),
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppLogo(size: 128),
        const SizedBox(height: 20),
        const AppWordmark(size: 34),
        const SizedBox(height: 14),
        GlassPanel(
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          outline: AppGradients.outlineBrand,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: const Text(
            'LIVE TV  ·  FILME  ·  SERIEN',
            style: TextStyle(
              color: AppColors.cyan,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.6,
            ),
          ),
        ),
      ],
    );
  }
}
