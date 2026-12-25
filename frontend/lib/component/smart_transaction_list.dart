import 'package:flutter/material.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/Utils/ErrorUtil.dart';
import 'package:tracko/Utils/AppLog.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/Utils/SettingUtil.dart';
import 'package:tracko/component/interfaces.dart';
import 'package:tracko/component/month_picker_dialog.dart';
import 'package:tracko/component/transaction_list_widget.dart';
import 'package:tracko/controllers/TransactionController.dart';
import 'package:tracko/models/transaction.dart';
import 'package:tracko/repositories/transaction_repository.dart';
import 'package:tracko/di/di.dart';
import 'package:intl/intl.dart' as DateFormatter;

enum TransactionViewMode {
  monthlyNavigation,
  continuousRange,
}

class SmartTransactionList extends StatefulWidget {
  // Filters
  final List<int>? accountIds;
  final int? categoryId;
  final int? transactionType;

  // View Mode & Dates
  final TransactionViewMode viewMode;
  final DateTime? initialMonth;
  final DateTime? startDate;
  final DateTime? endDate;

  // UI
  final Widget? headerWidget;
  final Function(DateTime newMonth)? onMonthChanged;

  /// Called whenever the list loads again, so that figures shown with it
  /// can do the same.
  final VoidCallback? onRefresh;

  const SmartTransactionList({
    Key? key,
    this.accountIds,
    this.categoryId,
    this.transactionType,
    required this.viewMode,
    this.initialMonth,
    this.startDate,
    this.endDate,
    this.headerWidget,
    this.onMonthChanged,
    this.onRefresh,
  }) : super(key: key);

  @override
  State<SmartTransactionList> createState() => _SmartTransactionListState();
}

class _SmartTransactionListState extends State<SmartTransactionList> {
  final RefreshController _refreshController = RefreshController();
  final ScrollController _scrollController = ScrollController();
  List<Transaction> _transactions = [];
  bool _isLoading = true;
  String? _error;
  bool _hasMore = true;
  bool _isLoadingMore = false;

  /// The page to load next, which is also how many are loaded.
  int _currentPage = 0;

  /// Changes when the list loads again, so that older answers are dropped.
  int _generation = 0;
  static const int _pageSize = 20;

  DateTime? _currentMonthValue;
  DateTime get _currentMonth =>
      _currentMonthValue ?? widget.initialMonth ?? SettingUtil.currentMonth;

  @override
  void initState() {
    super.initState();
    _currentMonthValue = widget.initialMonth ?? SettingUtil.currentMonth;
    _scrollController.addListener(_onScroll);
    // Trigger initial load after the widget is fully initialized
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadFromStart();
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200 &&
        _hasMore &&
        !_isLoadingMore &&
        !_isLoading) {
      _onLoading();
    }
  }

  @override
  void didUpdateWidget(covariant SmartTransactionList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.viewMode == TransactionViewMode.monthlyNavigation &&
        widget.initialMonth != null &&
        widget.initialMonth != oldWidget.initialMonth) {
      if (_currentMonthValue != widget.initialMonth) {
        _currentMonthValue = widget.initialMonth!;
        _loadFromStart();
      }
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _refreshController.dispose();
    super.dispose();
  }

  /// Loads the list again after a change. The old one stays until the new one is
  /// there, with as many pages, so that the user keeps their place.
  Future<void> refresh() => _load(keepPlace: _transactions.isNotEmpty);

  /// Loads the list again from the first page.
  Future<void> _loadFromStart() => _load(keepPlace: false);

  Future<void> _load({required bool keepPlace}) async {
    final generation = ++_generation;
    final pages = keepPlace ? _currentPage : 1;
    if (!mounted) return;
    setState(() {
      _error = null;
      if (!keepPlace) {
        _isLoading = true;
        _currentPage = 0;
        _hasMore = true;
        _transactions = [];
        _refreshController.resetNoData();
      }
    });
    widget.onRefresh?.call();
    try {
      final result = await _fetch(page: 0, size: pages * _pageSize);
      if (!mounted || generation != _generation) return;
      setState(() {
        _isLoading = false;
        _transactions = result.transactions;
        _hasMore = result.hasNext;
        _currentPage = pages;
      });
      if (_refreshController.isRefresh) _refreshController.refreshCompleted();
      if (_hasMore) {
        _refreshController.resetNoData();
      } else {
        _refreshController.loadNoData();
      }
    } catch (e, stack) {
      AppLog.d('[SmartTransactionList] load error: $e\n$stack');
      if (!mounted || generation != _generation) return;
      setState(() {
        _isLoading = false;
        _hasMore = false;
        _transactions = [];
        _error = ErrorUtil.message(e);
      });
      _refreshController.refreshFailed();
    }
  }

  Future<void> _onLoading() async {
    if (_isLoadingMore) {
      // Already loading via scroll — don't leave the pull-up footer stuck
      _refreshController.loadComplete();
      return;
    }
    if (!_hasMore) {
      _refreshController.loadNoData();
      return;
    }
    _isLoadingMore = true;
    final generation = _generation;
    try {
      AppLog.d('[SmartTransactionList] loading more data...');
      final result = await _fetch(page: _currentPage, size: _pageSize);
      if (!mounted) return;
      if (generation == _generation) {
        setState(() {
          _transactions.addAll(result.transactions);
          _hasMore = result.hasNext;
          _currentPage++;
        });
      }
      if (!_hasMore) {
        _refreshController.loadNoData();
      } else {
        _refreshController.loadComplete();
      }
    } catch (e, stack) {
      AppLog.d('[SmartTransactionList] load more error: $e\n$stack');
      if (!mounted) return;
      _refreshController.loadFailed();
    } finally {
      _isLoadingMore = false;
    }
  }

  Future<_FetchedTransactions> _fetch(
      {required int page, required int size}) async {
    List<Transaction> transactions;
    bool hasNext;
    if (widget.viewMode == TransactionViewMode.monthlyNavigation) {
      final response =
          await TransactionController.getTransactionsForSelectedMonthPaginated(
        accountIds: widget.accountIds,
        month: _currentMonth,
        page: page,
        size: size,
        categoryId: widget.categoryId,
      );
      transactions = response.transactions;
      hasNext = response.hasNext;
    } else {
      final response = await sl<TransactionRepository>().getAllPaginated(
        startDate: widget.startDate,
        endDate: widget.endDate,
        categoryId: widget.categoryId,
        accountIds: widget.accountIds,
        page: page,
        size: size,
        expand: true,
      );
      transactions = response['transactions'] ?? <Transaction>[];
      hasNext = response['hasNext'] ?? false;
    }

    // The backend does not filter by type.
    if (widget.transactionType != null) {
      transactions = transactions
          .where((t) => t.transactionType == widget.transactionType)
          .toList();
    }
    return _FetchedTransactions(transactions, hasNext);
  }

  void _goToMonth(int diff) {
    setState(() {
      _currentMonthValue =
          DateTime.utc(_currentMonth.year, _currentMonth.month + diff);
    });
    SettingUtil.setSelectedMonth(_currentMonth);
    widget.onMonthChanged?.call(_currentMonth);
    _loadFromStart();
  }

  Future<void> _selectMonth() async {
    final DateTime? picked = await showMonthPicker(
      context: context,
      initialDate: _currentMonth,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );

    if (picked != null) {
      final next = DateTime.utc(picked.year, picked.month);
      if (next != _currentMonth) {
        setState(() {
          _currentMonthValue = next;
        });
        SettingUtil.setSelectedMonth(_currentMonth);
        widget.onMonthChanged?.call(_currentMonth);
        _loadFromStart();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = SmartRefresher(
      controller: _refreshController,
      enablePullDown: true,
      enablePullUp: true,
      onRefresh: _loadFromStart,
      onLoading: _onLoading,
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
          if (widget.viewMode == TransactionViewMode.monthlyNavigation)
            SliverPersistentHeader(
              pinned: true,
              floating: true,
              delegate: _StickyMonthHeaderDelegate(
                context: context,
                selectedMonth: _currentMonth,
                onPrevious: () => _goToMonth(-1),
                onNext: () => _goToMonth(1),
                onSelect: _selectMonth,
              ),
            ),
          if (widget.headerWidget != null)
            SliverToBoxAdapter(
              child: widget.headerWidget!,
            ),
          if (_isLoading)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Center(
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),
                ),
              ),
            )
          else if (_error != null)
            SliverToBoxAdapter(
              child: LoadErrorView(message: _error!, onRetry: _loadFromStart),
            )
          else
            TransactionListWidget(
              transactions: _transactions,
              hasMore: _hasMore,
              isSliver: true,
              parent: this,
              // The tile has already deleted the transaction.
              onDelete: (_) => refresh(),
            ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 80)),
        ],
      ),
    );

    if (widget.viewMode == TransactionViewMode.monthlyNavigation) {
      return GestureDetector(
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity;
          if (v == null) return;
          if (v < -300) _goToMonth(1); // swipe left  → next month
          if (v > 300) _goToMonth(-1); // swipe right → prev month
        },
        child: body,
      );
    }
    return body;
  }
}

class _FetchedTransactions {
  final List<Transaction> transactions;
  final bool hasNext;

  _FetchedTransactions(this.transactions, this.hasNext);
}

class _StickyMonthHeaderDelegate extends SliverPersistentHeaderDelegate {
  final BuildContext context;
  final DateTime selectedMonth;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onSelect;

  _StickyMonthHeaderDelegate({
    required this.context,
    required this.selectedMonth,
    this.onPrevious,
    this.onNext,
    required this.onSelect,
  });

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      color: Theme.of(context).appBarTheme.backgroundColor ??
          Theme.of(context).primaryColor,
      child: SafeArea(
        top: false,
        bottom: false,
        child: SizedBox(
          height: 56.0, // Standard AppBar height
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: Icon(Icons.chevron_left, color: Colors.white),
                onPressed: onPrevious,
                tooltip: 'Previous month',
              ),
              Expanded(
                child: GestureDetector(
                  onTap: onSelect,
                  behavior: HitTestBehavior.opaque,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        DateFormatter.DateFormat('MMMM yyyy')
                            .format(selectedMonth),
                        style: TextStyle(
                          fontSize: 18,
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.arrow_drop_down, color: Colors.white),
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.chevron_right, color: Colors.white),
                onPressed: onNext,
                tooltip: 'Next month',
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  double get maxExtent => 56.0;

  @override
  double get minExtent => 56.0;

  @override
  bool shouldRebuild(_StickyMonthHeaderDelegate oldDelegate) {
    return selectedMonth != oldDelegate.selectedMonth ||
        onPrevious != oldDelegate.onPrevious ||
        onNext != oldDelegate.onNext;
  }
}
