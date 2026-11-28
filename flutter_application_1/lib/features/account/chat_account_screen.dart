// Giriş ekranı ve şifremi unuttum düğmesidir.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'chat_account.dart';
import '../pair/couple_service.dart';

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
  String? _linkedCode;
  String? _shortCode;
  String? _shortCodeError;
  String? _usernameShown;
  String? _error;
  bool _busy = true;
  bool _login = false;
  bool _change = false;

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
        _linkedCode = legacy;
        _login = legacy == null;
        _busy = false;
      });
    }
    try {
      final code = await ChatAccount.shortCode();
      if (mounted && code != null) {
        setState(() {
          _shortCode = code;
          _linkedCode = code;
          _shortCodeError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _shortCodeError = ChatAccount.errorMessage(error));
      }
    }
    try {
      final name = await ChatAccount.attachIdentity();
      if (mounted && name != null) setState(() => _usernameShown = name);
    } catch (_) {}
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
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_login && _password.text != _confirmation.text) {
      setState(() => _error = 'Şifreler aynı olmalı.');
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
          setState(() => _change = false);
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Şifren değiştirildi.')));
        }
      } else {
        final code = await ChatAccount.protect(_password.text);
        if (mounted) {
          setState(() {
            _linkedCode = code;
            if (code.replaceAll('-', '').length == 12) _shortCode = code;
          });
        }
      }
      _password.clear();
      _confirmation.clear();
      _oldPassword.clear();
    } catch (e) {
      if (mounted) setState(() => _error = ChatAccount.errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _signIn() async {
    try {
      await ChatAccount.signIn(_code.text, _password.text);
      return true;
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
      return true;
    }
  }

  Future<void> _retryShortCode() async {
    setState(() => _shortCodeError = null);
    try {
      final code = await ChatAccount.shortCode();
      if (!mounted || code == null) return;
      setState(() {
        _shortCode = code;
        _linkedCode = code;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _shortCodeError = ChatAccount.errorMessage(error));
      }
    }
  }

  Future<void> _forgot() async {
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(
        () => _error = 'Önce kullanıcı adını, e-postanı veya hesap kodunu yaz.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ChatAccount.sendPasswordReset(code);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Şifre sıfırlama bağlantısı gönderildi.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = ChatAccount.errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveLogin(Future<Object?> Function() save) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await save();
      final name = await ChatAccount.savedUsername();
      if (mounted) {
        setState(() => _usernameShown = name ?? _usernameShown);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Giriş bilgin kaydedildi.')),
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
    decoration: InputDecoration(labelText: label),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kişisel sohbet hesabı')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Kişilerin ve mesajların telefonunda ve emülatörde aynı hesapla açılır. Ortak alanın gizli kelimesi ayrıdır.',
          ),
          const SizedBox(height: 20),
          if (_linkedCode != null && !_login && !_change)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : () => setState(() => _login = true),
                icon: const Icon(Icons.login),
                label: const Text('Kullanıcı adı veya şifreyle giriş yap'),
              ),
            ),
          if (_linkedCode != null && !_login && !_change) ...[
            if (_shortCode != null) ...[
              const Text(
                'Kısa giriş kodun',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              SelectableText(_shortCode!),
            ] else ...[
              const Text('Kısa kod henüz alınamadı.'),
              if (_shortCodeError != null)
                Text(
                  _shortCodeError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              TextButton.icon(
                onPressed: _busy ? null : _retryShortCode,
                icon: const Icon(Icons.refresh),
                label: const Text('Kısa kodu yeniden al'),
              ),
            ],
            if (ChatAccount.currentCode != null &&
                ChatAccount.currentCode != _shortCode)
              const Text(
                'Eski uzun kodun da geçerlidir. Şifren ve sohbetlerin değişmez.',
              ),
            if (ChatAccount.currentCode != null &&
                ChatAccount.currentCode != _shortCode)
              ExpansionTile(
                title: const Text('Eski kod (yedek)'),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(ChatAccount.currentCode!),
                  ),
                ],
              ),
            if (_usernameShown != null)
              SelectableText('Kullanıcı adın: $_usernameShown'),
            if (_usernameShown?.trim().toLowerCase() != 'melek_daisy') ...[
              TextField(
                controller: _username,
                enabled: !_busy,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Kullanıcı adı'),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy
                      ? null
                      : () => _saveLogin(
                          () => ChatAccount.claimUsername(_username.text),
                        ),
                  child: const Text('Kullanıcı adını kaydet'),
                ),
              ),
            ],
            TextField(
              controller: _email,
              enabled: !_busy,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Giriş e-postası (isteğe bağlı)',
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy
                    ? null
                    : () =>
                          _saveLogin(() => ChatAccount.claimEmail(_email.text)),
                child: const Text('E-postayı kaydet'),
              ),
            ),
            const Text(
              'Girişte kullanıcı adın, bu e-posta veya eski kodun geçerlidir. Şifren değişmez.',
            ),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _linkedCode!));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Hesap kodu kopyalandı.')),
                  );
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('Kodu kopyala'),
            ),
            const Text(
              'Diğer cihazda “Mevcut hesabıma giriş yap” seçeneğine bu kodu ve şifreni gir. Kodunu sakla; e-posta ile şifre kurtarma yok.',
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: _busy ? null : () => setState(() => _change = true),
              child: const Text('Şifremi değiştir'),
            ),
          ] else ...[
            if (_login) ...[
              TextField(
                controller: _code,
                enabled: !_busy,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Kullanıcı adı, e-posta veya hesap kodu',
                ),
              ),
              const Text(
                'Bu cihazdaki sohbetler diğer hesapla birleştirilmez. Ortak alanı açmak için gizli kelimeni yeniden girmen gerekebilir.',
              ),
            ] else if (_change)
              _secret(_oldPassword, 'Mevcut şifre')
            else
              const Text(
                'Bunu önce kişilerinin bulunduğu telefonda yap. Mevcut sohbetlerin korunur. Kodunu ve şifreni sakla; e-posta ile şifre kurtarma yok.',
              ),
            _secret(
              _password,
              _login ? 'Şifre' : 'Yeni şifre (en az 8 karakter)',
            ),
            if (!_login) _secret(_confirmation, 'Şifreyi tekrar yaz'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(
                _login
                    ? 'Giriş yap'
                    : _change
                    ? 'Şifreyi değiştir'
                    : 'Mevcut sohbetlerimi hesabıma bağla',
              ),
            ),
            if (_login)
              TextButton(
                onPressed: _busy ? null : _forgot,
                child: const Text('Şifremi unuttum'),
              ),
          ],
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
          if (!_busy)
            TextButton(
              onPressed: () => setState(() {
                _login = !_login;
                _change = false;
                _error = null;
                _password.clear();
                _confirmation.clear();
                _oldPassword.clear();
              }),
              child: Text(
                _login
                    ? _linkedCode == null
                          ? 'Bu cihazdaki sohbetlerimi hesabıma bağla'
                          : 'Bu cihazdaki hesaba dön'
                    : 'Mevcut hesabıma giriş yap',
              ),
            ),
        ],
      ),
    ),
  );
}
