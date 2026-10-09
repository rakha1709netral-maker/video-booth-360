import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/models.dart';

const lime = Color(0xFFC9F86A);
const canvasColor = Color(0xFF101718);
const panelColor = Color(0xFF1B2425);

ThemeData boothTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: lime,
    brightness: Brightness.dark,
    primary: lime,
    surface: canvasColor,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: canvasColor,
    appBarTheme: const AppBarTheme(
      backgroundColor: canvasColor,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: panelColor,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: panelColor,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: panelColor,
      indicatorColor: Color(0xFF34422A),
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontSize: 34,
        height: 1.1,
        fontWeight: FontWeight.w700,
      ),
      headlineSmall: TextStyle(fontWeight: FontWeight.w700),
      titleMedium: TextStyle(fontWeight: FontWeight.w600),
    ),
  );
}

class BrandLoadingScreen extends StatefulWidget {
  const BrandLoadingScreen({super.key});

  @override
  State<BrandLoadingScreen> createState() => _BrandLoadingScreenState();
}

class _BrandLoadingScreenState extends State<BrandLoadingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Semantics(
        label: 'Memuat Arfaka Video Booth 360',
        image: true,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final reveal = Curves.easeOutCubic.transform(
              ((_controller.value - .06) / .64).clamp(0.0, 1.0),
            );
            final settle = Curves.easeOutBack.transform(
              ((_controller.value - .44) / .30).clamp(0.0, 1.0),
            );
            final fade = Curves.easeIn.transform(
              (_controller.value / .16).clamp(0.0, 1.0),
            );
            return Opacity(
              opacity: fade,
              child: Transform.scale(
                scale: .92 + .08 * settle,
                child: SizedBox(
                  width: 238,
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      widthFactor: reveal,
                      heightFactor: 1,
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
          child: Image.asset(
            'assets/brand/arfaka-loading-mark.png',
            fit: BoxFit.contain,
          ),
        ),
      ),
    ),
  );
}

void showError(BuildContext context, Object error) {
  final text = error.toString().replaceFirst(
    RegExp(r'^(Bad state: |Exception: )'),
    '',
  );
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(text),
      duration: const Duration(seconds: 6),
      showCloseIcon: true,
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.subtitle, this.action});
  final String title;
  final String? subtitle;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    subtitle!,
                    style: const TextStyle(color: Colors.white60),
                  ),
                ),
            ],
          ),
        ),
        ?action,
      ],
    ),
  );
}

class DurationSummary extends StatelessWidget {
  const DurationSummary(this.recipe, {super.key});
  final RenderRecipe recipe;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Expanded(
            child: _value(
              context,
              'DURASI REKAM',
              secondsLabel(recipe.sourceMs),
              Colors.white,
            ),
          ),
          const Icon(Icons.arrow_forward_rounded, color: Colors.white30),
          const SizedBox(width: 20),
          Expanded(
            child: _value(
              context,
              'VIDEO HASIL',
              secondsLabel(recipe.outputMs),
              lime,
            ),
          ),
        ],
      ),
    ),
  );
  Widget _value(
    BuildContext context,
    String label,
    String value,
    Color color,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: 10,
          letterSpacing: 1.2,
          color: Colors.white54,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        value,
        style: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    ],
  );
}

class PatternStrip extends StatelessWidget {
  const PatternStrip(this.recipe, {super.key});
  final RenderRecipe recipe;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < recipe.segments.length; i++) ...[
        if (i > 0) const SizedBox(width: 4),
        Expanded(
          flex: (recipe.segments[i].outputMs / 100).round().clamp(1, 1000),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: recipe.segments[i].speed < 1
                  ? lime
                  : const Color(0xFF344445),
              borderRadius: BorderRadius.circular(10),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  recipe.segments[i].label,
                  style: TextStyle(
                    color: recipe.segments[i].speed < 1
                        ? canvasColor
                        : Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ],
  );
}

Future<void> showQr(
  BuildContext context, {
  required String url,
  required String title,
  String? subtitle,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 4, 28, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(subtitle, textAlign: TextAlign.center),
              ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: QrImageView(
                data: url,
                size: 240,
                backgroundColor: Colors.white,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Colors.black,
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Colors.black,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: url));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Tautan disalin.')),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Salin link'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      try {
                        if (!await launchUrl(
                          Uri.parse(url),
                          mode: LaunchMode.externalApplication,
                        )) {
                          throw StateError('Tautan belum dapat dibuka.');
                        }
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      }
                    },
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Buka'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  ),
);

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.action,
    this.verticalPadding = 54,
  });
  final IconData icon;
  final String title;
  final String description;
  final Widget? action;
  final double verticalPadding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 30, vertical: verticalPadding),
    child: Column(
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: panelColor,
          ),
          child: Icon(icon, size: 52, color: lime),
        ),
        const SizedBox(height: 24),
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        Text(
          description,
          style: const TextStyle(color: Colors.white60, height: 1.5),
          textAlign: TextAlign.center,
        ),
        if (action != null) ...[const SizedBox(height: 24), action!],
      ],
    ),
  );
}
