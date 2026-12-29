import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'models/movie.dart';
import 'services/catalog_service.dart';

void main() => runApp(const FreeTubeCinemaApp());

class FreeTubeCinemaApp extends StatelessWidget {
  const FreeTubeCinemaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FreeTube Cinema',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0B0F),
        cardColor: const Color(0xFF16161F),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFE50914),
          secondary: Color(0xFFF5C518),
          surface: Color(0xFF16161F),
        ),
      ),
      home: const HomeShell(),
    );
  }
}

enum SortMode { ratingDesc, yearDesc, titleAsc }

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _service = CatalogService();
  int _tabIndex = 0;

  CatalogData? _catalog;
  Set<String> _watchlist = {};
  bool _loading = true;
  String? _error;

  String _selectedCategory = 'All';
  double _minRating = 0.0;
  SortMode _sortMode = SortMode.ratingDesc;
  String _searchQuery = '';
  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    _initData();
    // Check every minute if the 1-hour window has elapsed
    _syncTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_catalog != null &&
          DateTime.now().millisecondsSinceEpoch >= _catalog!.nextSyncAt) {
        _refreshCatalog();
      } else if (mounted) {
        setState(() {}); // Refresh countdown label
      }
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

  Future<void> _initData() async {
    final saved = await _service.loadWatchlist();
    setState(() => _watchlist = saved);
    await _refreshCatalog();
  }

  Future<void> _refreshCatalog({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _service.loadCatalog(forceRefresh: force);
      if (mounted) setState(() => _catalog = data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleWatchlist(String id) async {
    setState(() {
      if (_watchlist.contains(id)) {
        _watchlist.remove(id);
      } else {
        _watchlist.add(id);
      }
    });
    await _service.saveWatchlist(_watchlist);
  }

  List<String> get _categories {
    final set = <String>{'All'};
    for (final m in _catalog?.movies ?? const <Movie>[]) {
      set.addAll(m.categories);
    }
    return set.toList();
  }

  List<Movie> _filteredMovies({bool watchlistOnly = false}) {
    final list = (_catalog?.movies ?? const <Movie>[]).where((m) {
      if (watchlistOnly && !_watchlist.contains(m.id)) return false;
      if (_selectedCategory != 'All' && !m.categories.contains(_selectedCategory)) {
        return false;
      }
      if (m.rating < _minRating) return false;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final match = m.title.toLowerCase().contains(q) ||
            m.overview.toLowerCase().contains(q) ||
            m.categories.any((c) => c.toLowerCase().contains(q));
        if (!match) return false;
      }
      return true;
    }).toList();

    list.sort((a, b) {
      switch (_sortMode) {
        case SortMode.ratingDesc:
          return b.rating.compareTo(a.rating);
        case SortMode.yearDesc:
          return b.year.compareTo(a.year);
        case SortMode.titleAsc:
          return a.title.compareTo(b.title);
      }
    });
    return list;
  }

  void _openMovieSheet(Movie movie) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14141C),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _MovieDetailSheet(
        movie: movie,
        inWatchlist: _watchlist.contains(movie.id),
        onToggleWatchlist: () => _toggleWatchlist(movie.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0B0F),
        title: const Row(
          children: [
            Icon(Icons.play_circle_filled, color: Color(0xFFE50914)),
            SizedBox(width: 8),
            Text('FreeTube Cinema', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          PopupMenuButton<SortMode>(
            icon: const Icon(Icons.sort),
            onSelected: (mode) => setState(() => _sortMode = mode),
            itemBuilder: (_) => const [
              PopupMenuItem(value: SortMode.ratingDesc, child: Text('Top Rated')),
              PopupMenuItem(value: SortMode.yearDesc, child: Text('Newest First')),
              PopupMenuItem(value: SortMode.titleAsc, child: Text('Title A–Z')),
            ],
          ),
        ],
      ),
      body: _buildBody(),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF12121A),
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.movie_outlined), label: 'Discover'),
          NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
          NavigationDestination(icon: Icon(Icons.bookmark_border), label: 'Watchlist'),
          NavigationDestination(icon: Icon(Icons.sync), label: 'Sync'),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _catalog == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _catalog == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Sync failed:\n$_error', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => _refreshCatalog(force: true),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    switch (_tabIndex) {
      case 0:
        return _buildDiscoverTab();
      case 1:
        return _buildSearchTab();
      case 2:
        return _buildMovieGrid(_filteredMovies(watchlistOnly: true),
            emptyMessage: 'No saved movies yet.');
      default:
        return _buildSyncTab();
    }
  }

  Widget _buildDiscoverTab() {
    final movies = _filteredMovies();
    return RefreshIndicator(
      onRefresh: () => _refreshCatalog(force: true),
      child: Column(
        children: [
          SizedBox(
            height: 46,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              scrollDirection: Axis.horizontal,
              itemCount: _categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final cat = _categories[i];
                final selected = cat == _selectedCategory;
                return FilterChip(
                  label: Text(cat),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedCategory = cat),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Text('Min Rating: ${_minRating.toStringAsFixed(1)}★',
                    style: const TextStyle(fontSize: 13)),
                Expanded(
                  child: Slider(
                    value: _minRating,
                    min: 0,
                    max: 9,
                    divisions: 18,
                    onChanged: (v) => setState(() => _minRating = v),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildMovieGrid(movies)),
        ],
      ),
    );
  }

  Widget _buildSearchTab() {
    final movies = _filteredMovies();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: InputDecoration(
              hintText: 'Search title, genre, or synopsis...',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: const Color(0xFF16161F),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (v) => setState(() => _searchQuery = v),
          ),
        ),
        Expanded(child: _buildMovieGrid(movies, emptyMessage: 'No matching movies.')),
      ],
    );
  }

  Widget _buildMovieGrid(List<Movie> movies, {String emptyMessage = 'No movies found.'}) {
    if (movies.isEmpty) {
      return Center(child: Text(emptyMessage, style: const TextStyle(color: Colors.grey)));
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.62,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: movies.length,
      itemBuilder: (_, i) {
        final m = movies[i];
        return GestureDetector(
          onTap: () => _openMovieSheet(m),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF16161F),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (m.posterUrl != null)
                        CachedNetworkImage(
                          imageUrl: m.posterUrl!,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Container(color: const Color(0xFF1E1E2A)),
                          errorWidget: (_, __, ___) => const Icon(Icons.movie, size: 40),
                        )
                      else
                        const Center(child: Icon(Icons.movie, size: 40)),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color.fromRGBO(0, 0, 0, 0.78),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '★ ${m.rating.toStringAsFixed(1)}',
                            style: const TextStyle(
                              color: Color(0xFFF5C518),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${m.year} • ${m.categories.isNotEmpty ? m.categories.first : 'Movie'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSyncTab() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final minsLeft = _catalog == null
        ? 0
        : ((_catalog!.nextSyncAt - now) / 60000).clamp(0, 60).ceil();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          tileColor: const Color(0xFF16161F),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: const Text('Live Catalog Status'),
          subtitle: Text(
            '${_catalog?.movies.length ?? 0} movies cached • Next hourly sync in $minsLeft min',
          ),
          trailing: _loading
              ? const SizedBox(
                  width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: () => _refreshCatalog(force: true),
                ),
        ),
        const SizedBox(height: 12),
        const ListTile(
          tileColor: Color(0xFF16161F),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
          title: Text('Backend Endpoint'),
          subtitle: Text(CatalogService.apiEndpoint),
        ),
      ],
    );
  }
}

class _MovieDetailSheet extends StatefulWidget {
  final Movie movie;
  final bool inWatchlist;
  final VoidCallback onToggleWatchlist;

  const _MovieDetailSheet({
    required this.movie,
    required this.inWatchlist,
    required this.onToggleWatchlist,
  });

  @override
  State<_MovieDetailSheet> createState() => _MovieDetailSheetState();
}

class _MovieDetailSheetState extends State<_MovieDetailSheet> {
  late bool _saved;

  @override
  void initState() {
    super.initState();
    _saved = widget.inWatchlist;
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.movie;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.grey[700],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Text(m.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            '${m.year}  •  ★ ${m.rating.toStringAsFixed(1)} (${m.voteCount} votes)  •  ${m.categories.join(', ')}',
            style: const TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 14),
          Text(m.overview, style: const TextStyle(height: 1.45)),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.play_arrow),
                  label: Text(m.youtubeVideoId != null
                      ? 'Watch on YouTube'
                      : 'Find Free on YouTube'),
                  onPressed: () => launchUrl(
                    Uri.parse(m.watchUrl),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              IconButton.filledTonal(
                icon: Icon(_saved ? Icons.bookmark : Icons.bookmark_border),
                onPressed: () {
                  setState(() => _saved = !_saved);
                  widget.onToggleWatchlist();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}