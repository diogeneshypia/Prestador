import 'package:flutter/material.dart';

class AppResponsive {
  final BuildContext context;

  AppResponsive(this.context);

  MediaQueryData get _media => MediaQuery.of(context);

  double get width => _media.size.width;
  double get height => _media.size.height;
  double get pixelRatio => _media.devicePixelRatio;
  double get textScaleFactor => _media.textScaler.scale(1.0).clamp(0.85, 1.3);
  Orientation get orientation => _media.orientation;

  bool get isPhone => width < 600;
  bool get isTablet => width >= 600 && width < 960;
  bool get isDesktop => width >= 960;
  bool get isPortrait => orientation == Orientation.portrait;

  double scale(double base) {
    final effectiveDpi = pixelRatio * 160;
    final dpiFactor = (effectiveDpi / 160).clamp(0.75, 2.5);
    final widthFactor = (width / 375).clamp(0.75, 3.0);
    return (base * dpiFactor * widthFactor) / 2.0;
  }

  double get iconSize => scale(24);
  double get smallIconSize => scale(18);
  double get largeIconSize => scale(32);

  double get spacingXs => scale(4);
  double get spacingSm => scale(6);
  double get spacingMd => scale(8);
  double get spacingLg => scale(12);
  double get spacingXl => scale(16);
  double get spacingXxl => scale(24);

  EdgeInsets get screenPadding => EdgeInsets.fromLTRB(
    isTablet || isDesktop ? 24 : scale(16),
    scale(8),
    isTablet || isDesktop ? 24 : scale(16),
    scale(96),
  );

  EdgeInsets get cardPadding => EdgeInsets.all(scale(12));

  double get iconContainerSize => scale(44);

  int gridColumns({int phone = 2, int tablet = 3, int desktop = 4}) {
    if (isDesktop) return desktop;
    if (isTablet) return tablet;
    return phone;
  }

  double gridChildAspectRatio({double phone = 1.05, double tablet = 1.25, double desktop = 1.45}) {
    if (isDesktop) return desktop;
    if (isTablet) return tablet;
    return phone;
  }

  double get chartHeight => height * 0.28;
  double get barWidth => scale(8);

  double get maxContentWidth => isDesktop ? 800 : double.infinity;
}
