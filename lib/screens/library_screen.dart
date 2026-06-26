import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../main.dart';
import '../models/book.dart';
import '../models/category.dart';
import '../models/cloud_book.dart';
import '../services/cloud_service.dart';
import '../services/storage_service.dart';
import 'reader_screen.dart';

enum _ShelfSort { recent, title }

class _ShelfCategoryOption {
  const _ShelfCategoryOption({
    required this.key,
    required this.label,
    this.localCategoryId,
    this.cloudCategory,
  });

  final String key;
  final String label;
  final int? localCategoryId;
  final String? cloudCategory;

  static const all = _ShelfCategoryOption(
    key: 'all',
    label: '\u5168\u90e8\u56fe\u4e66',
  );
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _storage = StorageService();
  final _cloudService = CloudService();
  final _searchController = TextEditingController();
  List<Book> _books = [];
  List<_ShelfCategoryOption> _categoryOptions = const [
    _ShelfCategoryOption.all,
  ];
  String _selectedCategoryKey = _ShelfCategoryOption.all.key;
  _ShelfSort _sort = _ShelfSort.recent;
  bool _hideCloudBooks = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final db = AppScope.readDatabase(context);
    await _seedDefaultBooksIfNeeded();
    final categories = await db.getCategories();
    final books = await db.getBooks(query: _searchController.text);
    await _extractMissingCovers(books);
    var refreshedBooks = await db.getBooks(query: _searchController.text);
    final cloudBooks = await _loadCloudBooksForCategories(refreshedBooks);
    final cloudCategoryByTitle = <String, String>{
      for (final book in cloudBooks) book.title: book.category,
    };
    final categoryOptions = _buildCategoryOptions(categories, cloudBooks);
    var selectedCategory = categoryOptions
        .where((option) => option.key == _selectedCategoryKey)
        .firstOrNull;
    selectedCategory ??= _ShelfCategoryOption.all;

    if (selectedCategory.localCategoryId != null) {
      refreshedBooks = refreshedBooks
          .where((book) => book.categoryId == selectedCategory!.localCategoryId)
          .toList();
    } else if (selectedCategory.cloudCategory != null) {
      refreshedBooks = refreshedBooks
          .where(
            (book) =>
                cloudCategoryByTitle[book.title] ==
                selectedCategory!.cloudCategory,
          )
          .toList();
    }
    refreshedBooks = _sortBooks(
      refreshedBooks,
      hideCloudBooks: _hideCloudBooks,
      sort: _sort,
    );
    if (!mounted) return;
    setState(() {
      _categoryOptions = categoryOptions;
      _selectedCategoryKey = selectedCategory!.key;
      _books = refreshedBooks;
      _loading = false;
    });
  }

  List<_ShelfCategoryOption> _buildCategoryOptions(
    List<BookCategory> localCategories,
    List<CloudBook> cloudBooks,
  ) {
    final cloudCategoryNames =
        cloudBooks
            .map((book) => book.category.trim())
            .where(
              (category) =>
                  category.isNotEmpty && category != '\u672a\u5206\u7c7b',
            )
            .toSet()
            .toList()
          ..sort();

    return [
      _ShelfCategoryOption.all,
      for (final category in localCategories)
        _ShelfCategoryOption(
          key: 'local:${category.id}',
          label: category.name,
          localCategoryId: category.id,
        ),
      for (final category in cloudCategoryNames)
        _ShelfCategoryOption(
          key: 'cloud:$category',
          label: '\u4e91\u7aef\uff1a$category',
          cloudCategory: category,
        ),
    ];
  }

  Future<List<CloudBook>> _loadCloudBooksForCategories(
    List<Book> localBooks,
  ) async {
    try {
      return await _cloudService.fetchBooks(
        localTitles: localBooks.map((book) => book.title).toSet(),
        localIdsByTitle: {for (final book in localBooks) book.title: book.id},
      );
    } on AuthRequiredException {
      return const [];
    } catch (_) {
      return const [];
    }
  }

  List<Book> _sortBooks(
    List<Book> books, {
    required bool hideCloudBooks,
    required _ShelfSort sort,
  }) {
    final sorted = hideCloudBooks
        ? books.where((book) => !book.synced).toList()
        : List<Book>.of(books);
    if (sort == _ShelfSort.title) {
      sorted.sort((a, b) => a.title.compareTo(b.title));
    }
    return sorted;
  }

  Future<void> _extractMissingCovers(List<Book> books) async {
    final db = AppScope.readDatabase(context);
    for (final book in books) {
      if (book.coverPath != null && book.coverPath!.isNotEmpty) continue;
      var coverPath = await _storage.extractCover(book.path);
      if (coverPath == null && book.path.endsWith('default_notes.epub')) {
        await _storage.importAssetBook(
          assetPath: 'assets/books/default_notes.epub',
          fileName: 'default_notes.epub',
          overwrite: true,
        );
        coverPath = await _storage.extractCover(book.path);
      }
      if (coverPath != null) {
        await db.updateBookCover(book.id, coverPath);
      }
    }
  }

  Future<void> _seedDefaultBooksIfNeeded() async {
    final db = AppScope.readDatabase(context);
    final books = await db.getBooks();
    await _seedDefaultBookIfMissing(
      existingBooks: books,
      assetPath: 'assets/books/default_notes.epub',
      fileName: 'default_notes.epub',
      title: '\u6781\u7b80\u8d44\u6cbb\u901a\u9274 - \u9605\u8bfb\u7b14\u8bb0',
      author: '\u5f20\u5b8f\u5112',
    );
    await _seedDefaultBookIfMissing(
      existingBooks: books,
      assetPath: 'assets/books/default_logic.epub',
      fileName: 'default_logic.epub',
      title:
          '\u903b\u8f91\u5b66\u5165\u95e8\uff1a\u6e05\u6670\u601d\u8003\u3001\u7406\u6027\u751f\u6d3b\u768488\u4e2a\u903b\u8f91\u5b66\u5e38\u8bc6',
      author: '\u683c\u6851',
    );
  }

  Future<void> _seedDefaultBookIfMissing({
    required List<Book> existingBooks,
    required String assetPath,
    required String fileName,
    required String title,
    required String author,
  }) async {
    final db = AppScope.readDatabase(context);
    final relativePath = 'books/$fileName';
    final alreadyExists = existingBooks.any(
      (book) => book.path == relativePath || book.title == title,
    );
    if (alreadyExists) return;

    final imported = await _storage.importAssetBook(
      assetPath: assetPath,
      fileName: fileName,
    );
    final relative = await _storage.relativePath(imported.path);
    final coverPath = await _storage.extractCover(relative);
    await db.addBook(
      Book(
        id: 0,
        title: title,
        author: author,
        path: relative,
        coverPath: coverPath,
        addedAt: DateTime.now(),
      ),
    );
  }

  Future<void> _importEpub() async {
    final db = AppScope.readDatabase(context);
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: ['epub'],
    );
    if (result == null) return;

    var added = 0;
    for (final file in result.files) {
      if (file.path == null) continue;
      final imported = await _storage.importBookFile(file.path!);
      final relative = await _storage.relativePath(imported.path);
      final coverPath = await _storage.extractCover(relative);
      await db.addBook(
        Book(
          id: 0,
          title: p.basenameWithoutExtension(file.name),
          path: relative,
          coverPath: coverPath,
          addedAt: DateTime.now(),
        ),
      );
      added++;
    }

    await _load();
    if (!mounted || added == 0) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('\u5df2\u6dfb\u52a0 $added \u672c\u56fe\u4e66')),
    );
  }

  Future<void> _deleteBook(Book book) async {
    final db = AppScope.readDatabase(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('\u5220\u9664\u56fe\u4e66'),
        content: Text(
          '\u786e\u5b9a\u5220\u9664\u300a${book.title}\u300b\u5417\uff1f\u672c\u5730\u6587\u4ef6\u4e5f\u4f1a\u79fb\u9664\u3002',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('\u53d6\u6d88'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('\u5220\u9664'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _storage.deleteRelativeFile(book.path);
    await db.deleteBook(book.id);
    await _load();
  }

  Future<void> _openReader(Book book) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ReaderScreen(book: book)),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        toolbarHeight: 86,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 18,
        title: const Text(
          '\u4e66\u67b6',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: '娣诲姞鍥句功',
            onPressed: _importEpub,
            icon: const Icon(Icons.add, size: 34, color: Color(0xff36a9e8)),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Column(
        children: [
          _SearchBox(controller: _searchController, onChanged: (_) => _load()),
          const Divider(height: 1),
          _ShelfToolbar(
            count: _books.length,
            categories: _categoryOptions,
            selectedCategoryKey: _selectedCategoryKey,
            sort: _sort,
            hideCloudBooks: _hideCloudBooks,
            onCategoryChanged: (categoryKey) {
              setState(() => _selectedCategoryKey = categoryKey);
              _load();
            },
            onSortChanged: (sort) {
              setState(() => _sort = sort);
              _load();
            },
            onHideCloudChanged: (value) {
              setState(() => _hideCloudBooks = value);
              _load();
            },
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _books.isEmpty
                ? const _EmptyShelf()
                : RefreshIndicator(
                    onRefresh: _load,
                    child: GridView.builder(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 26,
                            crossAxisSpacing: 22,
                            childAspectRatio: 0.46,
                          ),
                      itemCount: _books.length,
                      itemBuilder: (context, index) {
                        final book = _books[index];
                        return _BookCard(
                          book: book,
                          onTap: () => _openReader(book),
                          onDelete: () => _deleteBook(book),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SearchBox extends StatelessWidget {
  const _SearchBox({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      child: SizedBox(
        height: 56,
        child: TextField(
          controller: controller,
          onChanged: onChanged,
          style: const TextStyle(fontSize: 18),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xffeeeeee),
            prefixIcon: const Icon(Icons.search, size: 30),
            hintText: '\u8f93\u5165\u4e66\u540d,\u8fdb\u884c\u7b5b\u9009',
            hintStyle: const TextStyle(color: Color(0xff8d8d8d)),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ),
    );
  }
}

class _ShelfToolbar extends StatelessWidget {
  const _ShelfToolbar({
    required this.count,
    required this.categories,
    required this.selectedCategoryKey,
    required this.sort,
    required this.hideCloudBooks,
    required this.onCategoryChanged,
    required this.onSortChanged,
    required this.onHideCloudChanged,
  });

  final int count;
  final List<_ShelfCategoryOption> categories;
  final String selectedCategoryKey;
  final _ShelfSort sort;
  final bool hideCloudBooks;
  final ValueChanged<String> onCategoryChanged;
  final ValueChanged<_ShelfSort> onSortChanged;
  final ValueChanged<bool> onHideCloudChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xfff7f7f7),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _ShelfDropdown<String>(
                  value: selectedCategoryKey,
                  items: categories
                      .map(
                        (category) => DropdownMenuItem<String>(
                          value: category.key,
                          child: Text(category.label),
                        ),
                      )
                      .toList(),
                  onChanged: onCategoryChanged,
                ),
              ),
              const SizedBox(width: 18),
              SizedBox(
                width: 128,
                child: _ShelfDropdown<_ShelfSort>(
                  value: sort,
                  items: const [
                    DropdownMenuItem<_ShelfSort>(
                      value: _ShelfSort.recent,
                      child: Text('\u6700\u8fd1\u6392\u5e8f'),
                    ),
                    DropdownMenuItem<_ShelfSort>(
                      value: _ShelfSort.title,
                      child: Text('\u4e66\u7c4d\u6392\u5e8f'),
                    ),
                  ],
                  onChanged: onSortChanged,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                height: 34,
                child: Checkbox(
                  value: hideCloudBooks,
                  activeColor: const Color(0xff36a9e8),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (value) => onHideCloudChanged(value ?? false),
                ),
              ),
              GestureDetector(
                onTap: () => onHideCloudChanged(!hideCloudBooks),
                child: const Text(
                  '\u9690\u85cf\u4e91\u7aef\u4e66\u7c4d',
                  style: TextStyle(fontSize: 15, color: Color(0xff666666)),
                ),
              ),
              const Spacer(),
              Text(
                '$count \u672c',
                style: const TextStyle(fontSize: 14, color: Color(0xff999999)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Divider(height: 1),
        ],
      ),
    );
  }
}

class _ShelfDropdown<T> extends StatelessWidget {
  const _ShelfDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: value,
        isExpanded: true,
        icon: const Icon(Icons.arrow_drop_down, color: Color(0xff9a9a9a)),
        borderRadius: BorderRadius.circular(8),
        dropdownColor: Colors.white,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: Colors.black,
        ),
        selectedItemBuilder: (context) => items
            .map(
              (item) => Align(
                alignment: Alignment.centerLeft,
                child: DefaultTextStyle.merge(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: item.child,
                ),
              ),
            )
            .toList(),
        items: items,
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({
    required this.book,
    required this.onTap,
    required this.onDelete,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      onLongPress: onDelete,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            book.progress > 0
                ? '1\u5468\u524d  \u8bfb\u8fc7'
                : '\u65b0\u6dfb\u52a0',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: book.progress > 0
                  ? const Color(0xffb0b0b0)
                  : const Color(0xfff28c28),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(child: _BookCover(book: book)),
          const SizedBox(height: 10),
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}

class _BookCover extends StatelessWidget {
  const _BookCover({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final coverPath = book.coverPath;
    if (coverPath != null && coverPath.isNotEmpty) {
      return FutureBuilder<String>(
        future: StorageService().absolutePath(coverPath),
        builder: (context, snapshot) {
          if (snapshot.hasData && File(snapshot.data!).existsSync()) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: Image.file(
                File(snapshot.data!),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    _GeneratedBookCover(book: book),
              ),
            );
          }
          return _GeneratedBookCover(book: book);
        },
      );
    }
    return _GeneratedBookCover(book: book);
  }
}

class _GeneratedBookCover extends StatelessWidget {
  const _GeneratedBookCover({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final colors = _coverColors(book.title);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(2),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 4,
              width: 36,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            const Spacer(),
            Text(
              book.title,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                height: 1.12,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (book.author != null && book.author!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                book.author!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.82),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Color> _coverColors(String title) {
    final palettes = [
      const [Color(0xffa84a3d), Color(0xff3b1512)],
      const [Color(0xff1f7a8c), Color(0xff0f2f3a)],
      const [Color(0xff215a4c), Color(0xff0f2f2b)],
      const [Color(0xffb7791f), Color(0xff4a2f0c)],
      const [Color(0xff354a77), Color(0xff17213c)],
    ];
    final index =
        title.codeUnits.fold<int>(0, (sum, unit) => sum + unit) %
        palettes.length;
    return palettes[index];
  }
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.library_books_outlined,
              size: 78,
              color: Colors.grey.shade300,
            ),
            const SizedBox(height: 14),
            const Text(
              '鏆傛棤鍥句功',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '鐐瑰嚮鍙充笂瑙掑姞鍙峰鍏?EPUB',
              style: TextStyle(color: Colors.grey.shade500),
            ),
          ],
        ),
      ),
    );
  }
}
