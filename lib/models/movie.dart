class Movie {
  final String id;
  final String title;
  final String year;
  final double rating;
  final int voteCount;
  final List<String> categories;
  final String overview;
  final String? posterUrl;
  final String? backdropUrl;
  final String? youtubeVideoId;
  final String watchUrl;

  const Movie({
    required this.id,
    required this.title,
    required this.year,
    required this.rating,
    required this.voteCount,
    required this.categories,
    required this.overview,
    required this.posterUrl,
    required this.backdropUrl,
    required this.youtubeVideoId,
    required this.watchUrl,
  });

  factory Movie.fromJson(Map<String, dynamic> json) {
    return Movie(
      id: json['id'].toString(),
      title: json['title'] ?? 'Untitled',
      year: json['year'] ?? 'N/A',
      rating: (json['rating'] as num?)?.toDouble() ?? 0.0,
      voteCount: (json['voteCount'] as num?)?.toInt() ?? 0,
      categories: List<String>.from(json['categories'] ?? const []),
      overview: json['overview'] ?? '',
      posterUrl: json['posterUrl'] as String?,
      backdropUrl: json['backdropUrl'] as String?,
      youtubeVideoId: json['youtubeVideoId'] as String?,
      watchUrl: json['watchUrl'] ?? 'https://www.youtube.com',
    );
  }
}

class CatalogData {
  final int updatedAt;
  final int nextSyncAt;
  final List<Movie> movies;

  const CatalogData({
    required this.updatedAt,
    required this.nextSyncAt,
    required this.movies,
  });

  factory CatalogData.fromJson(Map<String, dynamic> json) {
    return CatalogData(
      updatedAt: (json['updatedAt'] as num).toInt(),
      nextSyncAt: (json['nextSyncAt'] as num).toInt(),
      movies: (json['movies'] as List)
          .map((e) => Movie.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}