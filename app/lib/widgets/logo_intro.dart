import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// يعرض الإنترو مرة وحدة عند فتح التطبيق فوق الواجهة، ثم يختفي.
/// بالموقع الإنترو موجود بـ web/index.html (يغطي وقت التحميل)، فهنا يشتغل للأندرويد والآيفون فقط.
class IntroOverlay extends StatefulWidget {
  const IntroOverlay({super.key, required this.child});
  final Widget child;
  @override
  State<IntroOverlay> createState() => _IntroOverlayState();
}

class _IntroOverlayState extends State<IntroOverlay> {
  bool _show = !kIsWeb || const bool.fromEnvironment('FORCE_INTRO');
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      if (_show)
        Positioned.fill(
          child: LogoIntro(onDone: () => setState(() => _show = false)),
        ),
    ],
  );
}

/// إنترو الشعار: ظهور بضباب ودوران، توهج، لمعة تمر على الشعار، حلقة، شرارة، ثم النص.
/// نفس توقيتات ملف التصميم (Doctor-Ahmed-Intro.html).
class LogoIntro extends StatefulWidget {
  const LogoIntro({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<LogoIntro> createState() => _LogoIntroState();
}

class _LogoIntroState extends State<LogoIntro>
    with SingleTickerProviderStateMixin {
  static const _totalMs = 4200;
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _totalMs),
  );
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _close();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      precacheImage(
        const AssetImage('assets/images/intro_logo.webp'),
        context,
      ).whenComplete(() {
        if (!mounted) return;
        final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
        if (reduce) {
          _close();
        } else {
          _c.forward();
        }
      });
    });
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// تقدم مرحلة بين ثانيتين (مثل animation-delay و duration بالـ CSS)
  double _seg(double startS, double durS, [Curve curve = Curves.linear]) {
    final t = (_c.value * _totalMs / 1000 - startS) / durS;
    return curve.transform(t.clamp(0.0, 1.0));
  }

  static const _logoCurve = Cubic(.2, .9, .25, 1.15);
  static const _sweepCurve = Cubic(.45, 0, .2, 1);
  static const _outCurve = Cubic(.7, 0, .3, 1);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final stage = math.min(size.width * 0.62, 300.0);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return GestureDetector(
      onTap: _close, // اضغط للتخطي
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          // ---- الخروج
          final out = _seg(3.4, .8, _outCurve);
          // ---- الشعار
          final logo = _seg(.15, 1.1, _logoCurve);
          final logoOpacity = _seg(.15, 1.1, Curves.easeOut);
          // ---- التوهج
          final glowIn = _seg(.3, 1.4, Curves.easeOut);
          final pulse = math.sin(_seg(1.7, 1.6, Curves.easeInOut) * math.pi);
          // ---- الحلقة
          final ringT = _seg(2.25, 1.3, Curves.easeOut);
          final ringOn = _c.value * _totalMs / 1000 >= 2.25;
          // ---- اللمعات
          final sweep1 = _seg(1.25, 1.05, _sweepCurve);
          final sweep2 = _seg(1.55, .9, _sweepCurve);
          final beam = _seg(1.25, 1.05, _sweepCurve);
          // ---- الشرارة
          final spark = _seg(2.05, .7, Curves.easeOut);
          // ---- النصوص
          final tag = _seg(2.3, .7, Curves.easeOut);
          final credit = _seg(2.6, .6, Curves.easeOut);

          return Opacity(
            opacity: 1 - out,
            child: Transform.scale(
              scale: 1 + .04 * out,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0, -0.1),
                    radius: 0.9,
                    colors: [Color(0xFF063F40), Color(0xFF021F22)],
                    stops: [0, .7],
                  ),
                ),
                child: ClipRect(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: stage,
                        height: stage,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // توهج خلف الشعار
                            Positioned(
                              left: -stage * .18,
                              top: -stage * .18,
                              width: stage * 1.36,
                              height: stage * 1.36,
                              child: Opacity(
                                opacity: glowIn,
                                child: Transform.scale(
                                  scale: (.6 + .4 * glowIn) * (1 + .12 * pulse),
                                  child: const DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: RadialGradient(
                                        colors: [
                                          Color(0x8C2F9AA0),
                                          Color(0x406A6A96),
                                          Color(0x002F9AA0),
                                        ],
                                        stops: [0, .4, .68],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // موجة الحلقة
                            if (ringOn)
                              Positioned.fill(
                                child: Opacity(
                                  opacity: .9 * (1 - ringT),
                                  child: Transform.scale(
                                    scale: 1 + .7 * ringT,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: const Color(0xB378D2D7),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            // شعاع عريض يعبر الخلفية: يظهر وقت الحركة بس ويختفي بآخرها
                            if (beam > 0 && beam < 1)
                              Positioned(
                                left: stage * (-1.2 + 3.1 * beam),
                                top: -stage * .6,
                                width: stage * .28,
                                height: stage * 2.2,
                                child: Opacity(
                                  opacity: beam < .15
                                      ? beam / .15
                                      : (beam > .75 ? (1 - beam) / .25 : 1),
                                  child: Transform(
                                    transform: Matrix4.skewX(
                                      -18 * math.pi / 180,
                                    ),
                                    alignment: Alignment.center,
                                    child: ImageFiltered(
                                      imageFilter: ui.ImageFilter.blur(
                                        sigmaX: 6,
                                        sigmaY: 6,
                                      ),
                                      child: const DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              Color(0x00A0EBF0),
                                              Color(0x2EA0EBF0),
                                              Color(0x00A0EBF0),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            // الشعار + اللمعة المقصوصة على شكله
                            Positioned.fill(
                              child: Opacity(
                                opacity: logoOpacity,
                                child: Transform.rotate(
                                  angle: (-8 * (1 - logo)) * math.pi / 180,
                                  child: Transform.scale(
                                    scale: .55 + .45 * logo,
                                    child: ImageFiltered(
                                      imageFilter: ui.ImageFilter.blur(
                                        sigmaX: 14 * (1 - logoOpacity) + .001,
                                        sigmaY: 14 * (1 - logoOpacity) + .001,
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          Image.asset(
                                            'assets/images/intro_logo.webp',
                                            fit: BoxFit.contain,
                                          ),
                                          if (sweep1 > 0 && sweep1 < 1)
                                            _Shine(
                                              t: sweep1,
                                              width: .45,
                                              strong: true,
                                            ),
                                          if (sweep2 > 0 && sweep2 < 1)
                                            _Shine(
                                              t: sweep2,
                                              width: .22,
                                              strong: false,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // الشرارة
                            if (spark > 0 && spark < 1)
                              Positioned(
                                top: stage * .12,
                                right: stage * .14,
                                width: 26,
                                height: 26,
                                child: _Spark(t: spark),
                              ),
                            // النص
                            Positioned(
                              left: -stage * .5,
                              right: -stage * .5,
                              bottom: -stage * .34,
                              child: Opacity(
                                opacity: tag,
                                child: Transform.translate(
                                  offset: Offset(0, 10 * (1 - tag)),
                                  child: Text(
                                    'عيادة الدكتور أحمد لطب الأسنان',
                                    textAlign: TextAlign.center,
                                    textDirection: TextDirection.rtl,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontFamily: 'Zain',
                                      fontVariations: const [
                                        FontVariation('wght', 700),
                                      ],
                                      fontSize: (size.width * .06).clamp(
                                        20.0,
                                        26.0,
                                      ),
                                      height: 1.4,
                                      color: const Color(0xFFE6F6F6),
                                      decoration: TextDecoration.none,
                                      shadows: const [
                                        Shadow(
                                          color: Color(0x992F9AA0),
                                          blurRadius: 14,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // التوقيع
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: math.max(22, bottomInset + 8),
                        child: Opacity(
                          opacity: credit,
                          child: Transform.translate(
                            offset: Offset(0, 8 * (1 - credit)),
                            child: const Text(
                              'BY : SABER SHEEKHOO',
                              textAlign: TextAlign.center,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.9,
                                color: Color(0x8CCFE9EA),
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// لمعة تمر على الشعار، مقصوصة على شكله (البكسلات غير الشفافة فقط)
class _Shine extends StatelessWidget {
  const _Shine({required this.t, required this.width, required this.strong});
  final double t; // 0..1
  final double width; // عرض الشريط نسبة لعرض الشعار
  final bool strong;

  @override
  Widget build(BuildContext context) {
    // الحافة اليسرى للشريط تتحرك من -70% إلى 130%
    final left = -.7 + 2.0 * t;
    double at(double f) => left + width * f;
    final List<Color> colors;
    final List<double> fractions;
    if (strong) {
      colors = const [
        Color(0x00FFFFFF),
        Color(0x005AC8D2),
        Color(0x735AC8D2),
        Color(0xFFFFFFFF),
        Color(0x735AC8D2),
        Color(0x005AC8D2),
        Color(0x00FFFFFF),
      ];
      fractions = const [0, .12, .36, .5, .64, .88, 1];
    } else {
      colors = const [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)];
      fractions = const [0, .5, 1];
    }
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (rect) {
        // الشريط من x0 إلى x1 (نسبة لعرض الشعار)، مائل -18° مثل skewX بالتصميم
        final x0 = at(0), x1 = at(1);
        return LinearGradient(
          begin: Alignment(x0 * 2 - 1, 0),
          end: Alignment(x1 * 2 - 1, 0),
          colors: colors,
          stops: fractions,
          transform: _Skew(-18 * math.pi / 180),
        ).createShader(rect);
      },
      child: Image.asset('assets/images/intro_logo.webp', fit: BoxFit.contain),
    );
  }
}

class _Spark extends StatelessWidget {
  const _Spark({required this.t});
  final double t;
  @override
  Widget build(BuildContext context) {
    // 0→40%: يكبر لـ 1.2 ويدور 45°، 40→100%: يصغر ويختفي ويدور لـ 90°
    final double scale, opacity;
    if (t < .4) {
      scale = 1.2 * (t / .4);
      opacity = t / .4;
    } else {
      final k = (t - .4) / .6;
      scale = 1.2 * (1 - k);
      opacity = 1 - k;
    }
    final angle = 90 * t * math.pi / 180;
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(2),
        boxShadow: const [
          BoxShadow(color: Color(0xE6FFFFFF), blurRadius: 10, spreadRadius: 2),
        ],
      ),
    );
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Transform.rotate(
        angle: angle,
        child: Transform.scale(
          scale: scale,
          child: Stack(
            alignment: Alignment.center,
            children: [bar(26, 3), bar(3, 26)],
          ),
        ),
      ),
    );
  }
}

/// يميل التدرج (مثل skewX) حول منتصف الشعار
class _Skew extends GradientTransform {
  const _Skew(this.angle);
  final double angle;
  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final c = bounds.center;
    return Matrix4.translationValues(c.dx, c.dy, 0)
      ..multiply(Matrix4.skewX(angle))
      ..multiply(Matrix4.translationValues(-c.dx, -c.dy, 0));
  }
}
