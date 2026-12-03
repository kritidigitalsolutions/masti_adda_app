import 'package:get/get.dart';
import 'package:masti_adda_app/constants/enums.dart';
import 'package:masti_adda_app/features/home/controllers/home_controller.dart';
import 'package:masti_adda_app/features/home/models/category_detail_model.dart';
import 'package:masti_adda_app/features/home/models/category_model.dart';
import 'package:masti_adda_app/features/web_series/datasource/series_datasource.dart';
import 'package:masti_adda_app/features/web_series/model/SeriesModel.dart';
import 'package:masti_adda_app/shared/models/like_dislike_response.dart';

class SeriesController extends GetxController {
  // ── State ─────────────────────────────────────────────────────────────────
  final allSeriesStatus = Status.init.obs;
  final Rx<SeriesResponse?> allSeries = Rx(null);
  final RxBool isLoadingMore = false.obs;
  final RxBool hasMore = true.obs;
  int currentPage = 1;
  static const int pageSize = 10;

  final seriesDetailStatus = Status.init.obs;
  final Rx<Series?> seriesDetail = Rx(null);
  final RxBool isInteracting = false.obs;

  // ── Search & Filter State ──────────────────────────────────────────────────
  final searchStatus = Status.init.obs;
  final RxList<Series> searchedSeries = <Series>[].obs;
  final RxString currentSearchQuery = ''.obs;
  final RxInt selectedCategoryIndex = 0.obs;
  final RxBool isSearchOpen = false.obs;

  List<String> get categories {
    final list = <String>['All'];
    if (Get.isRegistered<HomeController>()) {
      final homeController = Get.find<HomeController>();
      for (final cat in homeController.categories) {
        if (!list.contains(cat.name)) list.add(cat.name);
      }
    }
    final all = allSeries.value?.series ?? [];
    for (final s in all.where((s) => s.isVisible)) {
      for (final g in s.genre) {
        final str = g.trim();
        if (str.isNotEmpty && !list.contains(str)) {
          list.add(str);
        }
      }
    }
    return list;
  }

  final _api = SeriesDatasource();

  void selectCategory(int index) {
    selectedCategoryIndex.value = index;
    if (index != 0) {
      _ensureCategorySeriesLoaded();
    }
  }

  void selectCategoryByName(String name, {String? slug}) {
    if (name.isEmpty && (slug == null || slug.isEmpty)) return;
    final cats = categories;
    String clean(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final targetName = clean(name);
    final targetSlug = slug != null ? clean(slug) : '';

    final index = cats.indexWhere((c) {
      final cLower = c.toLowerCase();
      final cClean = clean(c);
      return (name.isNotEmpty &&
              (cLower == name.toLowerCase() ||
                  (targetName.isNotEmpty && cClean == targetName))) ||
          (slug != null &&
              slug.isNotEmpty &&
              (cLower == slug.toLowerCase() ||
                  (targetSlug.isNotEmpty && cClean == targetSlug)));
    });
    if (index != -1) {
      selectedCategoryIndex.value = index;
    }
  }

  String get currentCategoryName {
    final cats = categories;
    if (selectedCategoryIndex.value >= 0 &&
        selectedCategoryIndex.value < cats.length) {
      return cats[selectedCategoryIndex.value];
    }
    return 'All';
  }

  void openSearch() {
    isSearchOpen.value = true;
  }

  void closeSearch() {
    isSearchOpen.value = false;
    currentSearchQuery.value = '';
    searchedSeries.clear();
    searchStatus.value = Status.init;
  }

  void clearSearch() {
    currentSearchQuery.value = '';
    searchedSeries.clear();
    searchStatus.value = Status.init;
  }

  Future<void> searchSeries(String query) async {
    final q = query.trim();
    currentSearchQuery.value = q;

    if (q.isEmpty) {
      searchStatus.value = Status.init;
      searchedSeries.clear();
      return;
    }

    searchStatus.value = Status.loading;
    try {
      final apiResults = await _api.searchSeries(q);
      if (apiResults.isNotEmpty) {
        searchedSeries.assignAll(apiResults.where((s) => s.isVisible));
        searchStatus.value = Status.success;
        return;
      }
    } catch (_) {}

    // Fallback to local match in loaded series
    final qLower = q.toLowerCase();
    final localList = allSeries.value?.series ?? [];
    final localMatches = localList.where((s) {
      if (!s.isVisible) return false;
      final titleMatch = s.title.toLowerCase().contains(qLower);
      final genreMatch = s.genre.any((g) => g.toLowerCase().contains(qLower));
      final descMatch = s.description.toLowerCase().contains(qLower);
      final langMatch = s.language.toLowerCase().contains(qLower);
      final castMatch =
          s.cast.any((c) => c.toString().toLowerCase().contains(qLower));
      final yearMatch = s.releaseYear.toString().contains(qLower);
      return titleMatch ||
          genreMatch ||
          descMatch ||
          langMatch ||
          castMatch ||
          yearMatch;
    }).toList();

    searchedSeries.assignAll(localMatches);
    searchStatus.value = Status.success;
  }

  List<Series> get filteredSeries {
    final query = currentSearchQuery.value.trim().toLowerCase();
    final selectedCategory = currentCategoryName;

    // Combine server search results with local series (deduplicated)
    final Set<String> seenIds = {};
    final List<Series> combinedList = [];

    if (query.isNotEmpty) {
      for (final s in searchedSeries) {
        if (s.isVisible && seenIds.add(s.id)) combinedList.add(s);
      }
      final local = allSeries.value?.series ?? [];
      for (final s in local) {
        if (s.isVisible && seenIds.add(s.id)) combinedList.add(s);
      }
    } else {
      for (final s in (allSeries.value?.series ?? [])) {
        if (s.isVisible && seenIds.add(s.id)) combinedList.add(s);
      }
    }

    // Also include series items from HomeController.categoryContents for the selected category
    if (selectedCategory != 'All' && Get.isRegistered<HomeController>()) {
      final homeCtrl = Get.find<HomeController>();
      final cat = _findCategoryByName(selectedCategory);
      if (cat != null) {
        final apiItems = homeCtrl.categoryContents[cat.id] ?? [];
        for (final c in apiItems) {
          if (!c.isVisible || c.id.isEmpty) continue;
          final t = c.type.toLowerCase().trim();
          final isSeriesType = t.contains('series') ||
              t == 'webseries' ||
              t == 'web_series';
          if (isSeriesType && seenIds.add(c.id)) {
            combinedList.add(_seriesFromContentModel(c));
          }
        }
      }
    }

    final matched = combinedList.where((item) {
      if (!item.isVisible) return false;
      final matchesCategory = selectedCategory == 'All' ||
          _matchesSeriesCategoryName(item, selectedCategory);

      if (!matchesCategory) return false;

      if (query.isEmpty) return true;

      final titleMatch = item.title.toLowerCase().contains(query);
      final genreMatch =
          item.genre.any((g) => g.toLowerCase().contains(query));
      final descMatch = item.description.toLowerCase().contains(query);
      final langMatch = item.language.toLowerCase().contains(query);
      final castMatch =
          item.cast.any((c) => c.toString().toLowerCase().contains(query));
      final yearMatch = item.releaseYear.toString().contains(query);

      return titleMatch ||
          genreMatch ||
          descMatch ||
          langMatch ||
          castMatch ||
          yearMatch;
    }).toList();

    matched.sort((a, b) {
      if (a.priority != b.priority) return a.priority.compareTo(b.priority);
      return b.rating.compareTo(a.rating);
    });

    return matched;
  }

  CategoryModel? _findCategoryByName(String catName) {
    if (!Get.isRegistered<HomeController>()) return null;
    final homeCtrl = Get.find<HomeController>();
    String clean(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final target = clean(catName);
    for (final cat in homeCtrl.categories) {
      if (cat.name.toLowerCase() == catName.toLowerCase() ||
          cat.slug.toLowerCase() == catName.toLowerCase() ||
          (target.isNotEmpty &&
              (clean(cat.name) == target || clean(cat.slug) == target))) {
        return cat;
      }
    }
    return null;
  }

  Series _seriesFromContentModel(ContentModel c) {
    return Series(
      id: c.id,
      title: c.title,
      description: c.description,
      genre: c.genre,
      releaseYear: c.releaseYear ?? 0,
      duration: c.duration,
      language: c.language,
      poster: c.poster,
      banner: c.banner,
      isComingSoon: c.isComingSoon,
      releaseDate: c.releaseDate,
      trailerUrl: '',
      isPremium: c.isPremium,
      priority: c.priority,
      rating: c.rating.toDouble(),
      isPopular: false,
      cast: c.cast,
      category: c.category,
      likes: c.likes,
      dislikes: c.dislikes,
      is18plus: c.is18plus,
      isHide: c.isHide,
      totalSeasons: 0,
      totalEpisodes: 0,
      createdAt: c.createdAt,
      updatedAt: c.updatedAt,
      slug: c.slug,
      v: 0,
      seasons: const [],
    );
  }

  bool _matchesSeriesCategoryName(Series series, String catName) {
    String clean(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final target = clean(catName);
    final cat = _findCategoryByName(catName);
    final catId = cat?.id.trim() ?? '';
    final catSlug = cat?.slug.trim().toLowerCase() ?? '';
    final cleanSlug = clean(catSlug);

    if (cat != null && Get.isRegistered<HomeController>()) {
      final apiItems = Get.find<HomeController>().categoryContents[cat.id];
      if (apiItems != null && apiItems.any((item) => item.id == series.id)) {
        return true;
      }
    }

    bool matchesValue(String val) {
      final v = val.trim();
      if (v.isEmpty) return false;
      final vLower = v.toLowerCase();
      final vClean = clean(v);
      return (catId.isNotEmpty && v == catId) ||
          vLower == catName.toLowerCase() ||
          (catSlug.isNotEmpty && vLower == catSlug) ||
          (target.isNotEmpty && vClean == target) ||
          (cleanSlug.isNotEmpty && vClean == cleanSlug);
    }

    for (final c in series.category) {
      if (c == null) continue;
      if (c is String) {
        if (matchesValue(c)) return true;
      } else if (c is Map) {
        final id = (c['_id'] ?? c['id'] ?? '').toString();
        final name = (c['name'] ?? '').toString();
        final slug = (c['slug'] ?? '').toString();
        if (matchesValue(id) || matchesValue(name) || matchesValue(slug)) {
          return true;
        }
      }
    }
    for (final g in series.genre) {
      if (matchesValue(g)) return true;
    }
    if (series.slug.isNotEmpty && matchesValue(series.slug)) {
      return true;
    }
    return false;
  }

  bool _isLoadingCategoryPages = false;

  Future<void> _ensureCategorySeriesLoaded() async {
    if (_isLoadingCategoryPages) return;
    _isLoadingCategoryPages = true;
    try {
      if (Get.isRegistered<HomeController>()) {
        final homeCtrl = Get.find<HomeController>();
        final cat = _findCategoryByName(currentCategoryName);
        if (cat != null && (homeCtrl.categoryContents[cat.id]?.isEmpty ?? true)) {
          await homeCtrl.refreshCategoryContent(cat.id);
        }
      }

      int attempts = 0;
      while (selectedCategoryIndex.value != 0 &&
          hasMore.value &&
          !isClosed &&
          attempts < 30) {
        attempts++;
        await fetchMoreSeries();
      }
    } finally {
      _isLoadingCategoryPages = false;
    }
  }

  // ── Actions ───────────────────────────────────────────────────────────────
  Future<void> fetchAllSeries() async {
    currentPage = 1;
    hasMore.value = true;
    allSeriesStatus.value = Status.loading;
    final result = await _api.allSeries(page: 1, limit: pageSize);
    if (result != null) {
      allSeries.value = result;
      if (result.series.isEmpty ||
          (result.pages > 0 && currentPage >= result.pages)) {
        hasMore.value = false;
      }
      allSeriesStatus.value = Status.success;
      if (selectedCategoryIndex.value != 0 && hasMore.value) {
        await _ensureCategorySeriesLoaded();
      }
    } else {
      allSeriesStatus.value = Status.error;
    }
  }

  Future<void> fetchMoreSeries() async {
    if (isLoadingMore.value || !hasMore.value) return;
    isLoadingMore.value = true;
    try {
      final nextPage = currentPage + 1;
      final result = await _api.allSeries(page: nextPage, limit: pageSize);
      if (result != null && result.series.isNotEmpty) {
        final existingList = allSeries.value?.series ?? [];
        final existingIds = existingList.map((s) => s.id).toSet();
        final newItems =
            result.series.where((s) => !existingIds.contains(s.id) && s.isVisible).toList();

        if (newItems.isNotEmpty) {
          final updatedList = List<Series>.from(existingList)..addAll(newItems);
          allSeries.value = allSeries.value?.copyWith(series: updatedList);
          currentPage = nextPage;
          if (result.pages > 0 && currentPage >= result.pages) {
            hasMore.value = false;
          }
        } else {
          hasMore.value = false;
        }
      } else {
        hasMore.value = false;
      }
    } catch (_) {
      // Don't mark fatal error on paginate, just stop
    } finally {
      isLoadingMore.value = false;
    }
  }

  Future<void> fetchSeriesDetail(String id) async {
    seriesDetailStatus.value = Status.loading;
    final result = await _api.seriesDetail(id: id);
    if (result != null) {
      seriesDetail.value = result;
      seriesDetailStatus.value = Status.success;
    } else {
      seriesDetailStatus.value = Status.error;
    }
  }

  Future<LikeDislikeResponse?> toggleLike(String id) async {
    isInteracting.value = true;
    try {
      final res = await _api.toggleLike(id);
      if (res != null && res.success) {
        if (seriesDetail.value != null && seriesDetail.value!.id == id) {
          seriesDetail.value = seriesDetail.value!.copyWith(
            likes: res.totalLikes,
            dislikes: res.totalDislikes,
          );
        }
        final currentSeries = allSeries.value?.series;
        if (currentSeries != null) {
          final index = currentSeries.indexWhere((s) => s.id == id);
          if (index != -1) {
            final updatedList = List<Series>.from(currentSeries);
            updatedList[index] = updatedList[index].copyWith(
              likes: res.totalLikes,
              dislikes: res.totalDislikes,
            );
            allSeries.value = allSeries.value?.copyWith(series: updatedList);
          }
        }
      }
      return res;
    } catch (_) {
      return null;
    } finally {
      isInteracting.value = false;
    }
  }

  Future<LikeDislikeResponse?> toggleDislike(String id) async {
    isInteracting.value = true;
    try {
      final res = await _api.toggleDislike(id);
      if (res != null && res.success) {
        if (seriesDetail.value != null && seriesDetail.value!.id == id) {
          seriesDetail.value = seriesDetail.value!.copyWith(
            likes: res.totalLikes,
            dislikes: res.totalDislikes,
          );
        }
        final currentSeries = allSeries.value?.series;
        if (currentSeries != null) {
          final index = currentSeries.indexWhere((s) => s.id == id);
          if (index != -1) {
            final updatedList = List<Series>.from(currentSeries);
            updatedList[index] = updatedList[index].copyWith(
              likes: res.totalLikes,
              dislikes: res.totalDislikes,
            );
            allSeries.value = allSeries.value?.copyWith(series: updatedList);
          }
        }
      }
      return res;
    } catch (_) {
      return null;
    } finally {
      isInteracting.value = false;
    }
  }
}
