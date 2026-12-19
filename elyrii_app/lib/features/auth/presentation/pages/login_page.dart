import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../app/app_dependencies.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimensions.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/utils/validators.dart';
import '../../../../routes/app_routes.dart';
import '../../data/native_identity.dart';
import '../providers/auth_provider.dart';
import '../widgets/arrival_widgets.dart';

class LoginPage extends StatefulWidget {
  final String initialEmail;
  const LoginPage({super.key, this.initialEmail = ''});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final _email = TextEditingController(text: widget.initialEmail);
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  late bool _welcome = widget.initialEmail.isEmpty;
  String? _error;
  bool _sendingLink = false;
  bool _linkSent = false;

  Future<void> _resend() async {
    if (_sendingLink || _linkSent) return;
    final auth = context.read<AuthProvider>();
    final session = auth.sessionRevision;
    final email = _email.text.trim();
    if (!Validators.isValidEmail(email)) {
      setState(() => _error = 'Entre une adresse email valide.');
      return;
    }
    setState(() => _sendingLink = true);
    try {
      await auth.resendVerification(email);
      if (!mounted || session != auth.sessionRevision) return;
      setState(() {
        _linkSent = true;
        _error = null;
      });
    } catch (_) {
      if (mounted && session == auth.sessionRevision) {
        setState(
          () => _error = 'Impossible de renvoyer le lien pour le moment. Réessaie plus tard.',
        );
      }
    } finally {
      if (mounted) setState(() => _sendingLink = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  IdentityProvider? _pendingProvider;

  Future<void> _signInWith(IdentityProvider provider) async {
    final auth = context.read<AuthProvider>();
    if (_sendingLink || _pendingProvider != null || auth.isLoading) return;
    final revision = auth.sessionRevision;
    FocusScope.of(context).unfocus();
    _password.clear();
    setState(() {
      _pendingProvider = provider;
      _error = null;
    });
    try {
      final identity = await NativeIdentity.request(provider);
      if (!mounted || identity == null || revision != auth.sessionRevision) {
        return;
      }
      final success = await auth.signInWith(identity);
      if (!mounted) return;
      if (success) {
        context.go(AppRoutes.home);
      } else {
        if ((auth.googleLinkRequired ||
                auth.status == AuthStatus.awaitingVerification) &&
            identity.email != null) {
          _email.text = identity.email!;
          _linkSent = false;
        }
        _error =
            auth.error ??
            'Connexion impossible. Réessaie ou utilise ton email.';
      }
    } catch (_) {
      _error = 'Connexion indisponible. Réessaie ou utilise ton email.';
    } finally {
      if (mounted) setState(() => _pendingProvider = null);
    }
  }

  Future<void> _login() async {
    final auth = context.read<AuthProvider>();
    if (_sendingLink ||
        _pendingProvider != null ||
        auth.isLoading ||
        !validateArrivalForm(_form.currentState!)) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    final success = await auth.login(
      email: _email.text.trim(),
      password: _password.text,
    );
    if (!mounted) return;
    if (success) {
      context.go(AppRoutes.home);
    } else {
      setState(
        () => _error = auth.error ?? 'La connexion n’a pas abouti. Réessaie.',
      );
    }
  }

  Future<void> _register() async {
    _password.clear();
    setState(() => _error = null);
    final email = await context.push<String>(AppRoutes.register);
    if (mounted && email != null) {
      setState(() {
        _email.text = email;
        _linkSent = false;
      });
    }
  }

  Future<void> _recoverPassword() async {
    FocusScope.of(context).unfocus();
    _password.clear();
    setState(() => _error = null);
    final email = await context.push<String>(
      AppRoutes.passwordReset,
      extra: _email.text.trim(),
    );
    if (mounted && email != null && email.isNotEmpty) _email.text = email;
  }

  Future<void> _demo() async {
    final auth = context.read<AuthProvider>();
    if (auth.isLoading) return;
    final deps = context.read<AppDependencies?>();
    if (deps != null) {
      await deps.startFreshDemoSession();
    } else {
      await auth.startDemoSession();
    }
    if (!mounted) return;
    if (!auth.isDemoSession) {
      setState(
        () => _error = auth.error ?? 'La démo est indisponible. Réessaie.',
      );
      return;
    }
    context.read<ValueNotifier<bool>?>()?.value = false;
    context.go(AppRoutes.profileSetup);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final busy = auth.isLoading || _pendingProvider != null || _sendingLink;
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_welcome) {
      return Scaffold(
        backgroundColor: AppColors.sectionBody(dark),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppDimensions.maxContentWidth,
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final actions = SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(
                    AppDimensions.pageHorizontalPadding,
                    AppDimensions.spacing16,
                    AppDimensions.pageHorizontalPadding,
                    AppDimensions.spacing32,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: AppDimensions.spacing12,
                      children: [
                        if (_error != null) ArrivalFeedback(_error),
                        ArrivalButton(
                          label: 'Se connecter',
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  _welcome = false;
                                  _error = null;
                                }),
                        ),
                        ArrivalButton(
                          label: 'Explorer sans compte',
                          busy: busy,
                          secondary: true,
                          onPressed: _demo,
                        ),
                      ],
                    ),
                  ),
                );
                const hero = Expanded(child: ArrivalScene(launch: true));
                if (box.maxWidth > box.maxHeight * 1.25) {
                  return Row(
                    children: [
                      hero,
                      Expanded(child: actions),
                    ],
                  );
                }
                return Column(
                  children: [
                    hero,
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: box.maxHeight * .64,
                      ),
                      child: actions,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    }
    return ArrivalFrame(
      title: 'Connexion',
      onBack: () => setState(() => _welcome = true),
      onInfo: () => showArrivalInfo(
        context,
        'Avec ou sans compte',
        'Connecte-toi ou essaie la démo sans créer de compte.',
      ),
      child: AutofillGroup(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Content de te revoir.',
                style: AppTextStyles.titleLarge(color: context.textPrimary),
              ),
              const SizedBox(height: AppDimensions.spacing20),
              ArrivalField(
                controller: _email,
                onChanged: (_) {
                  if (_linkSent) setState(() => _linkSent = false);
                },
                label: 'Email',
                icon: Icons.mail_outline_rounded,
                enabled: !busy,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                validator: (value) =>
                    Validators.isValidEmail(value?.trim() ?? '')
                    ? null
                    : 'Entre une adresse email valide.',
              ),
              const SizedBox(height: AppDimensions.spacing12),
              ArrivalField(
                controller: _password,
                label: 'Mot de passe',
                icon: Icons.lock_outline_rounded,
                password: true,
                enabled: !busy,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _login(),
                validator: (value) => value == null || value.isEmpty
                    ? 'Entre ton mot de passe.'
                    : null,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: busy ? null : _recoverPassword,
                  child: const Text('Mot de passe oublié ?'),
                ),
              ),
              ArrivalFeedback(_error),
              if (context.watch<AuthProvider>().googleLinkRequired)
                TextButton(
                  onPressed: busy
                      ? null
                      : () {
                          context.read<AuthProvider>().cancelGoogleLink();
                          setState(() => _error = null);
                        },
                  child: const Text('Continuer sans associer Google'),
                ),
              if (auth.status == AuthStatus.awaitingVerification)
                if (_linkSent)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      'Si ton compte attend une confirmation, tu recevras un nouveau lien par email.',
                      style: AppTextStyles.bodySmall(
                        color: context.textSecondary,
                      ),
                    ),
                  )
                else
                  TextButton(
                    onPressed: busy ? null : _resend,
                    child: Text(
                      _sendingLink
                          ? 'Envoi en cours…'
                          : 'Renvoyer le lien de confirmation',
                    ),
                  ),
              ArrivalButton(
                label: 'Se connecter',
                busy: auth.isLoading && _pendingProvider == null,
                onPressed: busy ? null : _login,
              ),
              const SizedBox(height: AppDimensions.spacing12),
              for (final provider in [
                if (NativeIdentity.appleEnabled) IdentityProvider.apple,
                if (NativeIdentity.googleEnabled) IdentityProvider.google,
              ]) ...[
                ArrivalButton(
                  secondary: true,
                  label: provider == IdentityProvider.apple
                      ? 'Continuer avec Apple'
                      : 'Continuer avec Google',
                  busy: _pendingProvider == provider,
                  icon: provider == IdentityProvider.apple ? Icons.apple : null,
                  onPressed: busy ? null : () => _signInWith(provider),
                ),
                const SizedBox(height: AppDimensions.spacing12),
              ],
              ArrivalButton(
                label: 'Essayer la démo',
                secondary: true,
                onPressed: busy ? null : _demo,
                icon: Icons.arrow_forward_rounded,
              ),
              const SizedBox(height: AppDimensions.spacing16),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Pas encore de compte ?',
                    style: AppTextStyles.bodySmall(
                      color: context.textSecondary,
                    ),
                  ),
                  TextButton(
                    onPressed: busy ? null : _register,
                    child: const Text('Créer un compte'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
