// Giriş ekranı ve şifremi unuttum düğmesidir.
import 'package:flutter/material.dart';
import 'chat_account.dart';
import '../pair/couple_service.dart';

/// Silme onayı; onaylanırsa yazılan şifre döner.
Future<String?> askDeletePassword(BuildContext context) async {
  var password = '';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Hesabını kalıcı olarak sil?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Hesabın, mesajların ve dosyaların sunucudan silinir. Geri alınamaz.',
          ),
          TextField(
            obscureText: true,
            onChanged: (value) => password = value,
            decoration: const InputDecoration(labelText: 'Şifren'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Sil'),
        ),
      ],
    ),
  );
  return ok == true ? password : null;
}

class ChatAccountScreen extends StatefulWidget {
  const ChatAccountScreen({super.key});
  @override
  State<ChatAccountScreen> createState() => _ChatAccountScreenState();
}

class _ChatAccountScreenState extends State<ChatAccountScreen> {
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  final _oldPassword = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _resetLogin = TextEditingController();
  String? _usernameShown;
  String? _emailShown;
  String? _error;
  bool _busy = true;
  bool _login = false;
  bool _change = false;
  bool _forced = false; // geçici şifre: yeni şifre belirlenmeden vazgeçilemez

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await CoupleService.ensureReady().timeout(const Duration(seconds: 8));
    } catch (_) {
      /* Kayıtlı hesap kodu çevrimdışı da gösterilir. */
    }
    final legacy = ChatAccount.currentCode;
    if (mounted) {
      setState(() {
        _login = legacy == null;
        _busy = false;
      });
    }
    try {
      // Uygulama kapatılıp açılsa da zorunluluk sürer.
      if (legacy != null &&
          await ChatAccount.passwordChangeRequired() &&
          mounted) {
        setState(() {
          _forced = true;
          _change = true;
          _login = false;
        });
      }
    } catch (_) {}
    try {
      final name = await ChatAccount.attachIdentity();
      if (mounted && name != null) setState(() => _usernameShown = name);
    } catch (_) {}
    try {
      final email = await ChatAccount.savedEmail();
      if (mounted) setState(() => _emailShown = email);
    } catch (_) {}
  }

  Future<void> _changeEmail() async {
    var value = _emailShown ?? '';
    final email = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Giriş e-postası'),
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          autocorrect: false,
          keyboardType: TextInputType.emailAddress,
          onChanged: (text) => value = text,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, value.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    if (email == null || email.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ChatAccount.claimEmail(email);
      if (mounted) setState(() => _emailShown = ChatAccount.emailKey(email));
    } catch (error) {
      if (mounted) setState(() => _error = ChatAccount.errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _code,
      _password,
      _confirmation,
      _oldPassword,
      _username,
      _email,
      _resetLogin,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_login && !_change && _password.text != _confirmation.text) {
      setState(() => _error = 'Şifreler aynı olmalı.');
      return;
    }
    if (!_login &&
        !_change &&
        ChatAccount.usernameKey(_username.text) == null) {
      setState(() => _error = 'Kullanıcı adını kontrol et.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_login) {
        final signedIn = await _signIn();
        if (signedIn && mounted) Navigator.pop(context);
      } else if (_change) {
        await ChatAccount.changePassword(_oldPassword.text, _password.text);
        if (mounted) {
          setState(() {
            _change = false;
            _forced = false;
          });
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Şifren değiştirildi.')));
        }
      } else {
        await ChatAccount.protect(_password.text);
        final requestedName = _username.text.trim();
        if (requestedName.isNotEmpty) {
          await ChatAccount.claimUsername(requestedName);
        }
        final requestedEmail = _email.text.trim();
        if (requestedEmail.isNotEmpty) {
          await ChatAccount.claimEmail(requestedEmail);
        }
        final name = await ChatAccount.savedUsername();
        if (mounted) {
          setState(() {
            _usernameShown = name;
            _login = false;
          });
        }
      }
      _password.clear();
      _confirmation.clear();
      if (!_change) _oldPassword.clear();
    } catch (e) {
      if (mounted) setState(() => _error = ChatAccount.errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _signIn() async {
    try {
      await ChatAccount.signIn(_code.text, _password.text);
      return await _checkTemporaryPassword();
    } on LocalChatHistoryRequiresConfirmation {
      if (!mounted) return false;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Bu cihazda sohbetler var'),
          content: const Text(
            'Başka hesaba geçersen bu cihazdaki anonim sohbetler silinmez, '
            'ancak yeni hesaba taşınmaz. Yine de giriş yapmak istiyor musun?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Giriş yap'),
            ),
          ],
        ),
      );
      if (confirmed != true) return false;
      await ChatAccount.signIn(
        _code.text,
        _password.text,
        allowSwitchWithLocalChats: true,
      );
      return await _checkTemporaryPassword();
    }
  }

  Future<bool> _checkTemporaryPassword() async {
    if (!await ChatAccount.passwordChangeRequired()) return true;
    if (mounted) {
      setState(() {
        _forced = true;
        _change = true;
        _login = false;
        _oldPassword.text = _password.text;
        _error =
            'Yönetici geçici şifre verdi. Devam etmek için yeni şifre belirle.';
      });
    }
    return false;
  }

  Future<void> _forgotPassword() async {
    if (_resetLogin.text.trim().isEmpty) _resetLogin.text = _code.text.trim();
    final login = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Şifremi unuttum'),
        content: TextField(
          controller: _resetLogin,
          autofocus: true,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Kullanıcı adı veya kayıtlı e-posta',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, _resetLogin.text),
            child: const Text('Talep gönder'),
          ),
        ],
      ),
    );
    if (login == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ChatAccount.requestPasswordReset(login);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Talebin yöneticiye iletildi. Onaylanınca yönetici sana 30 dakika '
              'geçerli bir geçici şifre verir; girip yeni şifreni belirlersin.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = ChatAccount.errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _secret(TextEditingController controller, String label) => TextField(
    controller: controller,
    obscureText: true,
    autocorrect: false,
    enableSuggestions: false,
    enabled: !_busy,
    textInputAction: TextInputAction.done,
    onSubmitted: (_) => _submit(),
    decoration: InputDecoration(labelText: label),
  );

  Future<void> _deleteAccount() async {
    final password = await askDeletePassword(context);
    if (password == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ChatAccount.deleteAccount(password);
      if (mounted) {
        setState(() {
          _usernameShown = null;
          _login = true;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = ChatAccount.errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = ChatAccount.currentCode != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Hesap')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (active) ...[
              Text(
                _usernameShown == null
                    ? 'Hesabın açık'
                    : 'Açık hesap: $_usernameShown',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              if (!_forced && !_login)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('E-posta'),
                  subtitle: Text(_emailShown ?? 'Kayıtlı değil'),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _busy ? null : _changeEmail,
                ),
              FilledButton.tonalIcon(
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        try {
                          await ChatAccount.signOut();
                          if (mounted) {
                            setState(() {
                              _usernameShown = null;
                              _login = true;
                              _change = false;
                              _forced = false;
                              _error = null;
                            });
                          }
                        } catch (error) {
                          if (mounted) {
                            setState(
                              () => _error = ChatAccount.errorMessage(error),
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                icon: const Icon(Icons.logout),
                label: const Text('Çıkış Yap'),
              ),
              if (!_forced)
                TextButton(
                  onPressed: _busy ? null : _deleteAccount,
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  child: const Text('Hesabımı sil'),
                ),
              const Divider(height: 32),
            ],
            if (!active || _login)
              TextField(
                controller: _code,
                enabled: !_busy,
                autocorrect: false,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Kullanıcı adı veya e-posta',
                ),
              ),
            if (_change) _secret(_oldPassword, 'Mevcut şifre'),
            if (!active || _login || _change)
              _secret(_password, _change ? 'Yeni şifre' : 'Şifre'),
            if (!_login && !_change && !active) ...[
              TextField(
                controller: _username,
                enabled: !_busy,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Kullanıcı adı'),
              ),
              TextField(
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'E-posta (isteğe bağlı)',
                ),
              ),
              _secret(_confirmation, 'Şifreyi tekrar yaz'),
            ],
            if (_login)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : _forgotPassword,
                  child: const Text('Şifremi unuttum'),
                ),
              ),
            const SizedBox(height: 12),
            if (!active || _login || _change)
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(
                  _login
                      ? 'Giriş Yap'
                      : _change
                      ? 'Şifreyi Değiştir'
                      : 'Hesap Oluştur',
                ),
              ),
            if (active && !_change)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _change = true;
                        _login = false;
                        _error = null;
                        _password.clear();
                      }),
                child: const Text('Şifreyi Değiştir'),
              ),
            if (active && !_login && !_change)
              TextButton(
                onPressed: _busy ? null : () => setState(() => _login = true),
                child: const Text('Başka hesaba giriş yap'),
              ),
            if (active && !_forced && (_login || _change))
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _login = false;
                        _change = false;
                        _error = null;
                        _password.clear();
                        _oldPassword.clear();
                      }),
                child: const Text('Vazgeç'),
              ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (!_busy && !active)
              TextButton(
                onPressed: () => setState(() {
                  _login = !_login;
                  _error = null;
                  _password.clear();
                  _confirmation.clear();
                }),
                child: Text(_login ? 'Hesap Oluştur' : 'Giriş ekranına dön'),
              ),
          ],
        ),
      ),
    );
  }
}
