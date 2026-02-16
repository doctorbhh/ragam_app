class SpotifyCredentials {
  final String accessToken;
  final int expirationTimestamp;
  final String spDcCookie;
  final String? spTCookie;

  SpotifyCredentials({
    required this.accessToken,
    required this.expirationTimestamp,
    required this.spDcCookie,
    this.spTCookie,
  });

  bool get isExpired =>
      DateTime.now().millisecondsSinceEpoch > expirationTimestamp;

  factory SpotifyCredentials.fromJson(Map<String, dynamic> json) {
    return SpotifyCredentials(
      accessToken: json['accessToken'],
      expirationTimestamp: json['expirationTimestamp'],
      spDcCookie: json['spDcCookie'],
      spTCookie: json['spTCookie'],
    );
  }

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'expirationTimestamp': expirationTimestamp,
        'spDcCookie': spDcCookie,
        'spTCookie': spTCookie,
      };
}
