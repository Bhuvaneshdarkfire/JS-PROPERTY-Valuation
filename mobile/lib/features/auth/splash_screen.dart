import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/theme.dart';
import '../../core/widgets/glass.dart' show BrandLogo;

/// Shown while the stored session and offline cases are restored; the router redirects afterwards.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: AppColors.graphite,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 32),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Spacer(flex: 2),
              BrandLogo(height: 170),
              SizedBox(height: 20),
              Text('Property Valuation', textAlign: TextAlign.center, style: TextStyle(fontFamily: AppFonts.display, fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
              SizedBox(height: 4),
              Text('Field Engineer App', textAlign: TextAlign.center, style: AppText.onDarkBody),
              SizedBox(height: 28),
              Center(child: SizedBox(width: 160, child: ClipRRect(borderRadius: BorderRadius.all(Radius.circular(4)), child: LinearProgressIndicator(minHeight: 6, backgroundColor: AppColors.graphiteSoft)))),
              SizedBox(height: 10),
              Text('Opening your saved cases…', textAlign: TextAlign.center, style: AppText.onDarkBody),
              Spacer(flex: 3),
              Text('JS FIELD VERIFICATION', textAlign: TextAlign.center, style: TextStyle(fontFamily: AppFonts.display, fontSize: 15, letterSpacing: 3, fontWeight: FontWeight.w700, color: Colors.white)),
              SizedBox(height: 6),
              Center(child: SizedBox(width: 36, height: 3, child: ColoredBox(color: AppColors.vermilion))),
              SizedBox(height: 8),
              Text('Works even without internet', textAlign: TextAlign.center, style: AppText.onDarkBody),
              SizedBox(height: 2),
              Text('v${AppConfig.appVersion}', textAlign: TextAlign.center, style: TextStyle(fontFamily: AppFonts.mono, fontSize: 12, color: Color(0xFF8A8D91))),
            ]),
          ),
        ),
      );
}
