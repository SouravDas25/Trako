import 'package:flutter/material.dart';

abstract class AsyncLoadState<T extends StatefulWidget> extends State<T> {
  @protected
  bool __isLoading = true;

  @protected
  bool __isError = false;

  @mustCallSuper
  void loadCompleteView() {
    __isLoading = false;
    __isError = false;
    if (mounted) setState(() {});
  }

  @mustCallSuper
  void loadFallbackView() {
    __isLoading = false;
    __isError = true;
    if (mounted) setState(() {});
  }

  Widget loadingWidget(BuildContext context) {
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: CircularProgressIndicator(),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    asyncLoad();
  }

//  @override
//  void didUpdateWidget(Widget oldWidget) {
//    super.didUpdateWidget(oldWidget);
//    __isLoading = true;
//    __isError = false;
//    asyncLoad();
//  }

  asyncLoad();

  /// Shows the loading view and loads again, after a failed load.
  void retryLoad() {
    setState(() => __isLoading = true);
    asyncLoad();
  }

  Widget fallbackWidget(BuildContext context);

  Widget completeWidget(BuildContext context);

  @override
  Widget build(BuildContext context) {
    if (__isLoading == true) {
      return loadingWidget(context);
    }
    if (__isLoading == false && __isError == true) {
      return fallbackWidget(context);
    }
    return completeWidget(context);
  }
}
