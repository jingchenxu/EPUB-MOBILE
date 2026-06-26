import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/auth_service.dart';

const _brandBlue = Color(0xff4db3ee);

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _authService = AuthService();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _captchaController = TextEditingController();
  bool _acceptedTerms = false;
  bool _obscurePassword = true;
  bool _loading = false;
  bool _captchaLoading = false;
  Uint8List? _captchaBytes;

  @override
  void initState() {
    super.initState();
    _loadCaptcha();
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  Future<void> _loadCaptcha() async {
    if (mounted) setState(() => _captchaLoading = true);
    try {
      final bytes = await _authService.fetchCaptcha();
      if (!mounted) return;
      setState(() {
        _captchaBytes = bytes;
        _captchaLoading = false;
      });
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(() => _captchaLoading = false);
      _showMessage(error.message);
    }
  }

  void _refreshCaptcha() {
    _captchaController.clear();
    _loadCaptcha();
  }

  Future<void> _login() async {
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    final captcha = _captchaController.text.trim();
    if (username.isEmpty || password.isEmpty) {
      _showMessage('请输入账号和密码');
      return;
    }
    if (captcha.isEmpty) {
      _showMessage('请输入图形验证码');
      return;
    }
    if (!_acceptedTerms) {
      _showMessage('请先阅读并同意用户服务条款及隐私条款');
      return;
    }

    setState(() => _loading = true);
    try {
      final session = await _authService.login(
        username: username,
        password: password,
        captcha: captcha,
      );
      if (mounted) Navigator.pop(context, session);
    } on AuthException catch (error) {
      _showMessage(error.message);
      _refreshCaptcha();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 44),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close,
                                color: Color(0xffcccccc)),
                            iconSize: 34,
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => _showMessage('注册功能待接入'),
                            child: const Text(
                              '注册',
                              style: TextStyle(
                                  color: Color(0xffbbbbbb), fontSize: 18),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 70),
                      const Text(
                        '登录账号',
                        style: TextStyle(
                          color: Color(0xff555555),
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 78),
                      _LoginTextField(
                        controller: _usernameController,
                        hintText: '请输入账号 (邮箱)',
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 34),
                      _LoginTextField(
                        controller: _passwordController,
                        hintText: '请输入密码',
                        obscureText: _obscurePassword,
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(
                                () => _obscurePassword = !_obscurePassword);
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility
                                : Icons.visibility_off,
                            color: const Color(0xffd0d0d0),
                          ),
                        ),
                      ),
                      const SizedBox(height: 34),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: _LoginTextField(
                              controller: _captchaController,
                              hintText: '请输入图形验证码',
                              keyboardType: TextInputType.text,
                            ),
                          ),
                          const SizedBox(width: 12),
                          GestureDetector(
                            onTap: _captchaLoading ? null : _refreshCaptcha,
                            child: Container(
                              width: 120,
                              height: 42,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xfff5f7ff),
                                border: Border.all(
                                  color: const Color(0xffe5e5e5),
                                ),
                              ),
                              child: _captchaLoading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : _captchaBytes == null
                                      ? const Icon(
                                          Icons.refresh,
                                          color: _brandBlue,
                                        )
                                      : Image.memory(
                                          _captchaBytes!,
                                          width: 120,
                                          height: 42,
                                          fit: BoxFit.cover,
                                          gaplessPlayback: true,
                                        ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _captchaLoading ? null : _refreshCaptcha,
                          child: const Text(
                            '看不清？点击刷新',
                            style: TextStyle(
                              color: _brandBlue,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 32,
                            height: 32,
                            child: Checkbox(
                              value: _acceptedTerms,
                              activeColor: _brandBlue,
                              side:
                                  const BorderSide(color: _brandBlue, width: 2),
                              onChanged: (value) {
                                setState(() => _acceptedTerms = value ?? false);
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text.rich(
                              TextSpan(
                                text: '已阅读并同意 ',
                                style: TextStyle(
                                    color: Color(0xff9e9e9e), fontSize: 17),
                                children: [
                                  TextSpan(
                                    text: '《最终用户服务条款》及《隐私条款》',
                                    style: TextStyle(color: _brandBlue),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 52),
                      SizedBox(
                        width: double.infinity,
                        height: 58,
                        child: FilledButton(
                          onPressed: _loading ? null : _login,
                          style: FilledButton.styleFrom(
                            backgroundColor: _brandBlue,
                            shape: const RoundedRectangleBorder(),
                          ),
                          child: _loading
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text(
                                  '马上登录',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                        ),
                      ),
                      Center(
                        child: TextButton(
                          onPressed: () => _showMessage('忘记密码功能待接入'),
                          child: const Text(
                            '忘记密码',
                            style: TextStyle(
                                color: Color(0xff666666), fontSize: 18),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          Expanded(child: Divider(color: Colors.grey.shade300)),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 22),
                            child: Text(
                              '三方登录',
                              style: TextStyle(
                                  color: Color(0xff666666), fontSize: 18),
                            ),
                          ),
                          Expanded(child: Divider(color: Colors.grey.shade300)),
                        ],
                      ),
                      const SizedBox(height: 28),
                      Center(
                        child: TextButton(
                          onPressed: () => _showMessage('第三方登录待接入'),
                          child: const Text(
                            '老用户如何使用三方登录?',
                            style: TextStyle(color: _brandBlue, fontSize: 18),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LoginTextField extends StatelessWidget {
  const _LoginTextField({
    required this.controller,
    required this.hintText,
    this.keyboardType,
    this.obscureText = false,
    this.suffixIcon,
  });

  final TextEditingController controller;
  final String hintText;
  final TextInputType? keyboardType;
  final bool obscureText;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      style: const TextStyle(fontSize: 20),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: const TextStyle(color: Color(0xffc8c8c8), fontSize: 20),
        suffixIcon: suffixIcon,
        enabledBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: Color(0xffe5e5e5)),
        ),
        focusedBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: _brandBlue),
        ),
      ),
    );
  }
}
