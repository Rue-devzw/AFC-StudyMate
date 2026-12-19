import 'package:afc_studymate/data/models/enums.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

class UserProfile {
  const UserProfile({
    required this.userId,
    required this.name,
    required this.role,
    required this.targetTrack,
    required this.translation,
    this.followedTracks = const [],
    this.followedSince = const {},
    this.followPeriods = const {},
    this.showTeacherGuides = false,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      userId: json['userId'] as String,
      name: json['name'] as String? ?? 'User',
      role: Role.fromStorage(json['role'] as String?),
      targetTrack: Track.values.firstWhere(
        (e) => e.name == json['targetTrack'],
        orElse: () => Track.search,
      ),
      followedTracks:
          (json['followedTracks'] as List<dynamic>? ??
                  [json['targetTrack'], 'daybreak', 'discovery'])
              .whereType<String>()
              .map(
                (name) => Track.values.firstWhere(
                  (t) => t.name == name,
                  orElse: () => Track.search,
                ),
              )
              .toList(),
      followedSince: _followDates(json),
      followPeriods: {
        for (final entry in (json['followPeriods'] as Map? ?? {}).entries)
          entry.key as String: (entry.value as List)
              .map((p) => Map<String, String>.from(p as Map))
              .toList(),
      },
      showTeacherGuides:
          json['showTeacherGuides'] as bool? ??
          (Role.fromStorage(json['role'] as String?) == Role.teacher),
      translation: Translation.values.firstWhere(
        (e) => e.name == json['translation'],
        orElse: () => Translation.kjv,
      ),
    );
  }

  static Map<String, String> _followDates(Map<String, dynamic> json) {
    final dates = Map<String, String>.from(json['followedSince'] as Map? ?? {});
    if (dates.isNotEmpty) return dates;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final tracks =
        json['followedTracks'] as List? ??
        [json['targetTrack'] ?? 'search', 'daybreak', 'discovery'];
    return {for (final track in tracks.whereType<String>()) track: today};
  }

  final String userId;
  final String name;
  final Role role;
  final Track targetTrack;
  final Translation translation;
  final List<Track> followedTracks;
  final Map<String, String> followedSince;
  final bool showTeacherGuides;
  final Map<String, List<Map<String, String>>> followPeriods;
  List<Map<String, String>> periodsFor(Track track) =>
      followPeriods[track.name] ??
      (followedSince[track.name] == null
          ? []
          : [
              {'start': followedSince[track.name]!},
            ]);
  List<Track> get effectiveFollowedTracks => followedTracks.isEmpty
      ? [targetTrack, Track.daybreak, Track.discovery]
      : followedTracks;

  /// Keep previous follow periods so catch-up ignores gaps, even when
  /// selecting an unfollowed Sunday School series as the new main one.
  UserProfile setFollowing(Track track, bool follow, {DateTime? now}) {
    if (track == targetTrack && !follow) return this;
    final tracks = effectiveFollowedTracks.toSet();
    if (tracks.contains(track) == follow) return this;
    final date = (now ?? DateTime.now()).toIso8601String().substring(0, 10);
    final history = [
      for (final period in periodsFor(track)) {...period},
    ];
    final since = {...followedSince};
    if (follow) {
      history.add({'start': date});
      tracks.add(track);
      since[track.name] = date;
    } else {
      if (history.isNotEmpty) history.last['end'] = date;
      tracks.remove(track);
      since.remove(track.name);
    }
    return copyWith(
      followedTracks: tracks.toList(),
      followedSince: since,
      followPeriods: {...followPeriods, track.name: history},
    );
  }

  UserProfile copyWith({
    String? userId,
    String? name,
    Role? role,
    Track? targetTrack,
    Translation? translation,
    List<Track>? followedTracks,
    Map<String, String>? followedSince,
    bool? showTeacherGuides,
    Map<String, List<Map<String, String>>>? followPeriods,
  }) {
    return UserProfile(
      userId: userId ?? this.userId,
      name: name ?? this.name,
      role: role ?? this.role,
      targetTrack: targetTrack ?? this.targetTrack,
      translation: translation ?? this.translation,
      followedTracks: followedTracks ?? this.followedTracks,
      followedSince: followedSince ?? this.followedSince,
      followPeriods: followPeriods ?? this.followPeriods,
      showTeacherGuides: showTeacherGuides ?? this.showTeacherGuides,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'userId': userId,
    'name': name,
    'role': role.name,
    'targetTrack': targetTrack.name,
    'translation': translation.name,
    'followedTracks': effectiveFollowedTracks.map((t) => t.name).toList(),
    'followedSince': followedSince,
    'followPeriods': followPeriods,
    'showTeacherGuides': showTeacherGuides,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserProfile &&
          runtimeType == other.runtimeType &&
          userId == other.userId &&
          name == other.name &&
          role == other.role &&
          targetTrack == other.targetTrack &&
          translation == other.translation &&
          showTeacherGuides == other.showTeacherGuides &&
          listEquals(effectiveFollowedTracks, other.effectiveFollowedTracks) &&
          mapEquals(followedSince, other.followedSince) &&
          const DeepCollectionEquality().equals(
            followPeriods,
            other.followPeriods,
          );

  @override
  int get hashCode =>
      userId.hashCode ^
      name.hashCode ^
      role.hashCode ^
      targetTrack.hashCode ^
      translation.hashCode ^
      showTeacherGuides.hashCode ^
      Object.hashAll(effectiveFollowedTracks) ^
      Object.hashAllUnordered(
        followedSince.entries.map((e) => Object.hash(e.key, e.value)),
      );
}
