import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class AppResources {
  // Color
  static const colorRed = Color(0xFFD32F2F);
  static const colorLightRed = Color(0xFFFF6659);
  static const colorDarkRed = Color(0xFF9A0007);
  static const colorDarkBlue = Color(0xFF101E39);
  static const colorLightGrey = Color(0xFFFAFAFA);

  /// Same as the native splash screen background (`appColor` in colors.xml)
  static const colorSplash = Color(0xFFE73C45);

  // Spacer
  static const spacerExtraTiny = SizedBox(width: 2, height: 2);
  static const spacerTiny = SizedBox(width: 5, height: 5);
  static const spacerSmall = SizedBox(width: 10, height: 10);
  static const spacerMedium = SizedBox(width: 15, height: 15);
  static const spacerLarge = SizedBox(width: 20, height: 20);
  static const spacerExtraLarge = SizedBox(width: 30, height: 30);
  static const spacerHuge = SizedBox(width: 50, height: 50);

  // Border Radius
  static const borderRadiusTiny = BorderRadius.all(Radius.circular(5));
  static const borderRadiusSmall = BorderRadius.all(Radius.circular(10));
  static const borderRadiusMedium = BorderRadius.all(Radius.circular(15));
  static const borderRadiusCard = BorderRadius.all(Radius.circular(8));

  // Padding
  static const paddingCardList = EdgeInsets.all(4);   // List of cards: complements the default Card margin (4) to get an even 8 spacing everywhere

  // Duration
  static const durationAnimationShort = Duration(milliseconds: 150);
  static const durationAnimationMedium = Duration(milliseconds: 250);
  static const durationAnimationLong = Duration(milliseconds: 500);

  // Formatter
  static final formatterFullDateTime = DateFormat('EEEE dd MMMM à HH:mm');
  static final formatterDateTime = DateFormat('EEEE dd à HH:mm');
  static final formatterDate = DateFormat('d MMMM yyyy');
  static final formatterParsableDate = DateFormat('yyyy-MM-dd');
  static final _formatterDay = DateFormat('EEEE d');
  static final formatterMonth = DateFormat('MMM');
  static final formatterTime = DateFormat('HH:mm');

  // Translation
  static const weekdayNamesShort = {
    DateTime.monday: 'Lu',
    DateTime.tuesday: 'Ma',
    DateTime.wednesday: 'Me',
    DateTime.thursday: 'Je',
    DateTime.friday: 'Ve',
    DateTime.saturday: 'Sa',
    DateTime.sunday: 'Di',
  };
  static const weekdayNames = {
    DateTime.monday: 'Lun',
    DateTime.tuesday: 'Mar',
    DateTime.wednesday: 'Mer',
    DateTime.thursday: 'Jeu',
    DateTime.friday: 'Ven',
    DateTime.saturday: 'Sam',
    DateTime.sunday: 'Dim',
  };
}

extension ExtendedDateTime on DateTime {
  String toDayString() => AppResources._formatterDay.format(this);
  String toReleaseDateDisplay() => AppResources.formatterDate.format(this);
}