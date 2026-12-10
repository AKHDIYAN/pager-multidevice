import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import '../../config/app_theme.dart';
import '../../providers/store_provider.dart';
import '../../services/auth_service.dart';
import '../../services/storage_service.dart';
import '../../widgets/server_url_dialog.dart';

/// ===================================================================
///  BRANDING LOGIN (desain Figma "Aksiva Design" > Login, node 234:2)
///  - Aset ada di `assets/images/` (sudah terdaftar di pubspec.yaml).
///    Bila sebuah file tidak ada, otomatis tampil ikon/teks bawaan Flutter.
///  - Teks judul, sapaan & footer bisa diubah di bawah ini.
/// ===================================================================
class LoginBranding {
  static const String wordmarkAsset = 'assets/images/antriless_wordmark.png';
  static const String iconMarkAsset = 'assets/images/antriless_icon_mark.svg';
  static const String eyeShowAsset = 'assets/images/login_eye_show.png';
  static const String eyeHideAsset = 'assets/images/login_eye_hide.png';

  static const String appName = 'Antriless';
  static const String title = 'LOGIN';
  static const String greeting = 'Selamat datang kembali';
  static const String footer = '© 2025 Pager F&B Systems. Hak Cipta Dilindungi.';
}

/// Token warna & tipografi dari desain Figma.
class _LoginStyle {
  static const Color pageBg = Color(0xFFFBF9F1);
  static const Color panelBg = Color(0xFFF0EEE6);
  static const Color fieldCardBg = Color(0xFFFFFDF5);
  static const Color inputBg = Color(0xFFFEF3C7);
  static const Color yellow = Color(0xFFFACC15);
  static const Color blue = Color(0xFF2563EB);
  static const Color footerText = Color(0xFF4B5563);
  static const Color black = AppTheme.borderBlack;

  /// Plus Jakarta Sans & JetBrains Mono: bila font belum dibundel di pubspec,
  /// Flutter memakai font sistem (sans-serif / monospace) sebagai cadangan.
  static const String sans = 'Plus Jakarta Sans';
  static const List<String> sansFallback = ['sans-serif'];
  static const String mono = 'JetBrains Mono';
  static const List<String> monoFallback = ['monospace', 'Courier New', 'Courier'];

  static const TextStyle label = TextStyle(
    fontFamily: sans,
    fontFamilyFallback: sansFallback,
    fontWeight: FontWeight.w500,
    fontSize: 13,
    height: 18.571 / 13,
    color: black,
  );

  static const TextStyle input = TextStyle(
    fontFamily: mono,
    fontFamilyFallback: monoFallback,
    fontWeight: FontWeight.w700,
    fontSize: 14.857,
    height: 22.286 / 14.857,
    color: black,
  );

  static List<BoxShadow> hardShadow(double offset) => [
        BoxShadow(color: black, offset: Offset(offset, offset), blurRadius: 0),
      ];
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();

  bool _obscure = true;
  bool _isLoading = false;
  String? _errorMessage;
  String _serverUrl = StorageService.getBaseUrl();
  final Future<String> _iconMarkSvg = rootBundle.loadString(LoginBranding.iconMarkAsset);

  @override
  void initState() {
    super.initState();
    _identifierController.text = StorageService.getLastIdentifier() ?? '';
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _openServerSettings() async {
    final saved = await showServerUrlDialog(context);
    if (saved != null && mounted) {
      setState(() {
        _serverUrl = saved;
        _errorMessage = null;
      });
    }
  }

  Future<void> _handleLogin() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final result = await AuthService.login(
      identifier: _identifierController.text,
      password: _passwordController.text,
    );

    if (!mounted) return;
    if (result.ok) {
      // Muat data toko milik akun ini, lalu kembali ke gerbang sesi di main.dart -> PosScreen.
      context.read<StoreProvider>().init();
      Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage = result.message;
      });
    }
  }

  // ----------------------------------------------------------------
  // UI (mengikuti desain Figma; responsif HP & tablet)
  // ----------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isCompact = width < 600;

    return Scaffold(
      backgroundColor: _LoginStyle.pageBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(isCompact),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Column(
                      children: [
                        Expanded(
                          child: Center(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                isCompact ? 16 : 24,
                                isCompact ? 32 : 64,
                                isCompact ? 16 : 24,
                                isCompact ? 32 : 64,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildIconMark(isCompact ? 112 : 142),
                                  SizedBox(height: isCompact ? 24 : 33),
                                  _buildFormCard(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        _buildFooter(isCompact),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Header putih: wordmark di kiri, pintasan URL server di kanan.
  Widget _buildHeader(bool isCompact) {
    return Container(
      height: 88,
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 16 : 20),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(bottom: BorderSide(color: _LoginStyle.black, width: 2)),
        boxShadow: const [BoxShadow(color: _LoginStyle.black, offset: Offset(0, 4), blurRadius: 0)],
      ),
      child: Row(
        children: [
          SizedBox(
            width: isCompact ? 150 : 188,
            height: isCompact ? 37.5 : 47,
            child: Image.asset(
              LoginBranding.wordmarkAsset,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  LoginBranding.appName,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppTheme.primaryNavy),
                ),
              ),
            ),
          ),
          const Spacer(),
          _buildServerButton(),
        ],
      ),
    );
  }

  Widget _buildServerButton() {
    return Tooltip(
      message: 'Pengaturan URL Server',
      child: Material(
        color: Colors.white,
        shape: const RoundedRectangleBorder(
          side: BorderSide(color: _LoginStyle.black, width: 1.857),
        ),
        child: InkWell(
          onTap: _isLoading ? null : _openServerSettings,
          child: const Padding(
            padding: EdgeInsets.all(10),
            child: Icon(Icons.dns_outlined, color: AppTheme.primaryNavy),
          ),
        ),
      ),
    );
  }

  /// Ikon aplikasi: kotak navy radius 21 berisi logo vektor (Figma 234:129).
  Widget _buildIconMark(double size) {
    final scale = size / 142;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppTheme.primaryNavy,
        borderRadius: BorderRadius.circular(21 * scale),
      ),
      child: Stack(
        children: [
          Positioned(
            left: 8.3 * scale,
            top: 27.66 * scale,
            width: 124.959 * scale,
            height: 86.183 * scale,
            child: FutureBuilder<String>(
              future: _iconMarkSvg,
              builder: (context, snap) {
                if (snap.hasData) return SvgPicture.string(snap.data!, fit: BoxFit.fill);
                if (snap.hasError) {
                  // Cadangan aman bila file SVG belum ada.
                  return Icon(Icons.storefront, size: 72 * scale, color: Colors.white);
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormCard() {
    return Container(
      constraints: const BoxConstraints(maxWidth: 402),
      padding: const EdgeInsets.symmetric(horizontal: 17.857, vertical: 25.857),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _LoginStyle.black, width: 1.857),
        boxShadow: _LoginStyle.hardShadow(5.571),
      ),
      child: Form(
        key: _formKey,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTitleBanner(),
              const SizedBox(height: 14.857),
              _buildGreeting(),
              const SizedBox(height: 14.857),
              _buildFieldCard(
                label: 'Username atau Email',
                child: _buildPill(
                  child: TextFormField(
                    controller: _identifierController,
                    enabled: !_isLoading,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.username, AutofillHints.email],
                    style: _LoginStyle.input,
                    cursorColor: _LoginStyle.black,
                    decoration: _pillInputDecoration('kasir / owner@kedai.id'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Username atau email wajib diisi' : null,
                    onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                  ),
                ),
              ),
              const SizedBox(height: 23),
              _buildFieldCard(
                label: 'Password',
                child: Row(
                  children: [
                    Expanded(
                      child: _buildPill(
                        child: TextFormField(
                          controller: _passwordController,
                          focusNode: _passwordFocus,
                          enabled: !_isLoading,
                          obscureText: _obscure,
                          obscuringCharacter: '*',
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.password],
                          style: _LoginStyle.input,
                          cursorColor: _LoginStyle.black,
                          decoration: _pillInputDecoration('Password akun toko'),
                          validator: (v) => (v == null || v.isEmpty) ? 'Password wajib diisi' : null,
                          onFieldSubmitted: (_) => _isLoading ? null : _handleLogin(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 44),
                    _buildEyeToggle(),
                  ],
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 14.857),
                _buildErrorBox(_errorMessage!),
              ],
              const SizedBox(height: 14.857),
              _buildSubmitPanel(),
              const SizedBox(height: 12),
              _buildServerInfo(),
            ],
          ),
        ),
      ),
    );
  }

  /// Banner kuning "LOGIN" + garis bawah (Figma 234:6).
  Widget _buildTitleBanner() {
    return Container(
      padding: const EdgeInsets.only(bottom: 9.286),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _LoginStyle.black, width: 1.857)),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 1.857, vertical: 7.857),
        decoration: BoxDecoration(
          color: _LoginStyle.yellow,
          border: Border.all(color: _LoginStyle.black, width: 1.857),
          boxShadow: _LoginStyle.hardShadow(2.786),
        ),
        alignment: Alignment.center,
        child: const SizedBox(
          height: 36,
          child: Center(
            child: Text(
              LoginBranding.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: _LoginStyle.mono,
                fontFamilyFallback: _LoginStyle.monoFallback,
                fontWeight: FontWeight.w700,
                fontSize: 31.857,
                height: 1,
                color: _LoginStyle.black,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Pita biru "Selamat datang kembali" (Figma 234:11).
  Widget _buildGreeting() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.571, vertical: 9.857),
      decoration: BoxDecoration(
        color: _LoginStyle.panelBg,
        border: Border.all(color: _LoginStyle.black, width: 1.857),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7.428),
        decoration: BoxDecoration(
          color: _LoginStyle.blue,
          border: Border.all(color: _LoginStyle.black, width: 1.857),
          boxShadow: _LoginStyle.hardShadow(1.857),
        ),
        child: const Text(
          LoginBranding.greeting,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: _LoginStyle.sans,
            fontFamilyFallback: _LoginStyle.sansFallback,
            fontWeight: FontWeight.w500,
            fontSize: 15,
            height: 18.571 / 15,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  /// Kartu input krem dengan label (Figma 234:15 / 236:173).
  Widget _buildFieldCard({required String label, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(11.143),
      decoration: BoxDecoration(
        color: _LoginStyle.fieldCardBg,
        border: Border.all(color: _LoginStyle.black, width: 1.857),
        boxShadow: _LoginStyle.hardShadow(1.857),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: _LoginStyle.label),
          const SizedBox(height: 7.429),
          child,
        ],
      ),
    );
  }

  /// "Pill" kuning muda tempat teks input (Figma 234:23).
  Widget _buildPill({required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.358, vertical: 2.786),
      decoration: BoxDecoration(
        color: _LoginStyle.inputBg,
        border: Border.all(color: _LoginStyle.black, width: 0.929),
      ),
      child: child,
    );
  }

  InputDecoration _pillInputDecoration(String hint) {
    return InputDecoration(
      isDense: true,
      contentPadding: EdgeInsets.zero,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      hintText: hint,
      hintStyle: _LoginStyle.input.copyWith(
        fontWeight: FontWeight.w400,
        color: _LoginStyle.black.withValues(alpha: 0.35),
      ),
      errorStyle: const TextStyle(
        fontFamily: _LoginStyle.sans,
        fontFamilyFallback: _LoginStyle.sansFallback,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: AppTheme.dangerRed,
      ),
    );
  }

  /// Tombol mata show/hide password, gambar dari Figma (234:82 & 236:161).
  Widget _buildEyeToggle() {
    return Semantics(
      button: true,
      label: _obscure ? 'Tampilkan password' : 'Sembunyikan password',
      child: Tooltip(
        message: _obscure ? 'Tampilkan password' : 'Sembunyikan password',
        child: InkWell(
          onTap: () => setState(() => _obscure = !_obscure),
          child: _obscure
              // Figma 234:82 — kotak 50x30, gambar 110.34% x 327.82%, geser -6.3% / -131.33%
              ? _croppedAsset(
                  asset: LoginBranding.eyeShowAsset,
                  boxWidth: 50,
                  boxHeight: 30,
                  widthFactor: 1.1034,
                  heightFactor: 3.2782,
                  leftFactor: -0.063,
                  topFactor: -1.3133,
                  fallback: Icons.visibility_outlined,
                )
              // Figma 236:161 — kotak 51x30, gambar 275.19% x 846.58%, geser -21.91% / -532.09%
              : _croppedAsset(
                  asset: LoginBranding.eyeHideAsset,
                  boxWidth: 51,
                  boxHeight: 30,
                  widthFactor: 2.7519,
                  heightFactor: 8.4658,
                  leftFactor: -0.2191,
                  topFactor: -5.3209,
                  fallback: Icons.visibility_off_outlined,
                ),
        ),
      ),
    );
  }

  /// Menampilkan potongan gambar persis seperti crop di Figma; bila file tidak ada pakai ikon bawaan.
  Widget _croppedAsset({
    required String asset,
    required double boxWidth,
    required double boxHeight,
    required double widthFactor,
    required double heightFactor,
    required double leftFactor,
    required double topFactor,
    required IconData fallback,
  }) {
    return SizedBox(
      width: boxWidth,
      height: boxHeight,
      child: ClipRect(
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: boxWidth * leftFactor,
              top: boxHeight * topFactor,
              width: boxWidth * widthFactor,
              height: boxHeight * heightFactor,
              child: Image.asset(
                asset,
                fit: BoxFit.fill,
                // Cadangan aman: ikon bawaan tepat di area kotak bila aset gagal dimuat.
                errorBuilder: (_, __, ___) => Stack(
                  children: [
                    Positioned(
                      left: -boxWidth * leftFactor,
                      top: -boxHeight * topFactor,
                      width: boxWidth,
                      height: boxHeight,
                      child: Icon(fallback, size: 26, color: _LoginStyle.black),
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

  Widget _buildErrorBox(String message) {
    return Container(
      padding: const EdgeInsets.all(11.143),
      decoration: BoxDecoration(
        color: AppTheme.dangerRed.withValues(alpha: 0.08),
        border: Border.all(color: AppTheme.dangerRed, width: 1.857),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: AppTheme.dangerRed, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: _LoginStyle.label.copyWith(color: AppTheme.dangerRed, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  /// Panel abu + tombol kuning "MASUK" (Figma 234:37).
  Widget _buildSubmitPanel() {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: _LoginStyle.panelBg,
        border: Border.all(color: _LoginStyle.black, width: 1.857),
      ),
      child: Center(
        child: Container(
          decoration: BoxDecoration(
            color: _isLoading ? const Color(0xFFFCE38A) : _LoginStyle.yellow,
            border: Border.all(color: _LoginStyle.black, width: 0.929),
            boxShadow: _LoginStyle.hardShadow(1.857),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: _isLoading ? null : _handleLogin,
              child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.929, vertical: 8.929),
              child: SizedBox(
                height: 22.286,
                child: Center(
                  widthFactor: 1,
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 3, color: _LoginStyle.black),
                        )
                      : const Text(
                          'MASUK',
                          style: TextStyle(
                            fontFamily: _LoginStyle.mono,
                            fontFamilyFallback: _LoginStyle.monoFallback,
                            fontWeight: FontWeight.w700,
                            fontSize: 24.857,
                            height: 1,
                            color: _LoginStyle.black,
                          ),
                        ),
                ),
              ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Info server aktif + pintasan ubah URL.
  Widget _buildServerInfo() {
    return InkWell(
      onTap: _isLoading ? null : _openServerSettings,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            const Icon(Icons.cloud_outlined, size: 16, color: _LoginStyle.footerText),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Server: $_serverUrl',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _LoginStyle.label.copyWith(fontSize: 12, color: _LoginStyle.footerText),
              ),
            ),
            Text(
              'Ubah',
              style: _LoginStyle.label.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppTheme.primaryNavy,
                decoration: TextDecoration.underline,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(bool isCompact) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, isCompact ? 20 : 10, 20, isCompact ? 20 : 8),
      constraints: BoxConstraints(minHeight: isCompact ? 0 : 114),
      decoration: const BoxDecoration(
        color: _LoginStyle.panelBg,
        border: Border(top: BorderSide(color: _LoginStyle.black, width: 2)),
      ),
      alignment: Alignment.center,
      child: SafeArea(
        top: false,
        child: Text(
          LoginBranding.footer,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: _LoginStyle.sans,
            fontFamilyFallback: _LoginStyle.sansFallback,
            fontWeight: FontWeight.w500,
            fontSize: isCompact ? 13 : 20,
            height: isCompact ? 1.4 : 16 / 20,
            color: _LoginStyle.footerText,
          ),
        ),
      ),
    );
  }
}
