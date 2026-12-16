import 'package:cinetime/services/app_service.dart';

import '_models.dart';

class Theater extends Identifiable implements Comparable<Theater> {
  const Theater({
    required ApiId id,
    required this.name,
    this.street,
    this.zipCode,
    this.city,
    this.distance,
    this.poster,
  }) : super(id);

  final String name;
  final String? street;
  final String? zipCode;
  final String? city;

  /// Logo path, like [Movie.poster] (use `AppService.api.getImageUrl` to get the full url).
  /// Null if the theater has no logo.
  final String? poster;

  Theater withPoster(String? poster) => Theater(
    id: id,
    name: name,
    street: street,
    zipCode: zipCode,
    city: city,
    distance: distance,
    poster: poster,
  );

  final double? distance;  // Distance to user's position when searching, in km
  String? get distanceDisplay {
    if (distance == null)
      return null;

    if (distance! < 1)
      return '${(distance! * 1000).toInt()}m';

    return '${distance!.toStringAsFixed(1)}km';
  }

  String get fullAddress {
    final lines = <String?>[];
    if (street?.isNotEmpty == true)
      lines.add(street);

    final line2parts = <String?>[];
    if (zipCode?.isNotEmpty == true)
      line2parts.add(zipCode);
    if (city?.isNotEmpty == true)
      line2parts.add(city);

    final line2 = line2parts.join(' ');
    if (line2.isNotEmpty == true)
      lines.add(line2);

    return lines.join('\n');
  }

  @override
  int compareTo(Theater other) => name.compareTo(other.name);

  factory Theater.fromJson(Map<String, dynamic> json) => Theater(
    id: AppService.api.decodeStoredId(json['id']),
    name: json['name'],
    street: json['street'],
    zipCode: json['zipCode'],
    city: json['city'],
    poster: json['poster'],
  );
  Map<String, dynamic> toJson() => {
    'id': id.encodedId,
    'name': name,
    'street': street,
    'zipCode': zipCode,
    'city': city,
    'poster': poster,
  };
}

extension ExtendedTheaterIterable on Iterable<Theater> {
  String toIdListString() => map((t) => t.id.id).join(',');
}