import 'package:flutter/material.dart';
import 'package:adguard_home_manager/l10n/app_localizations.dart';

import 'package:adguard_home_manager/config/globals.dart';
import 'package:adguard_home_manager/widgets/liquid_glass/liquid_glass_surface.dart';

class FloatingSearchBar extends StatefulWidget {
  final void Function(String) onSearchCompleted;
  final RenderBox? searchButtonRenderBox;
  final String? existingSearchValue;
  final void Function(String)? onSearchFieldUpdated;
  final void Function()? onSearchFieldCleared;

  const FloatingSearchBar({
    super.key,
    required this.onSearchCompleted,
    required this.searchButtonRenderBox,
    this.existingSearchValue,
    this.onSearchFieldUpdated,
    this.onSearchFieldCleared,
  });

  @override
  State<FloatingSearchBar> createState() => _SearchState();
}

class _SearchState extends State<FloatingSearchBar> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    if (widget.existingSearchValue != null) {
      _searchController.text = widget.existingSearchValue!;
    }

    super.initState();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final position = widget.searchButtonRenderBox?.localToGlobal(Offset.zero);
    final navContext = globalNavigatorKey.currentContext ?? context;
    final topPadding = MediaQuery.of(navContext).viewPadding.top;
    final glassEnabled = isLiquidGlassEnabled(context);

    final inputField = TextFormField(
      controller: _searchController,
      onChanged: (v) {
        setState(() {});
        if (widget.onSearchFieldUpdated != null) {
          widget.onSearchFieldUpdated!(v);
        }
      },
      onFieldSubmitted: (v) {
        widget.onSearchCompleted(v);
        Navigator.pop(context);
      },
      autofocus: true,
      decoration: InputDecoration(
        hintText: AppLocalizations.of(context)!.search,
        prefixIcon: const Icon(Icons.search_rounded),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: true,
        fillColor: glassEnabled
            ? Colors.transparent
            : Colors.grey.withValues(alpha: 0.2),
        suffixIcon: _searchController.text != ""
            ? IconButton(
                onPressed: () {
                  setState(() => _searchController.text = "");
                  if (widget.onSearchFieldCleared != null) {
                    widget.onSearchFieldCleared!();
                  }
                },
                icon: const Icon(
                  Icons.close_rounded,
                  size: 20,
                ),
                tooltip: AppLocalizations.of(context)!.clearSearch,
              )
            : null,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
    );

    return GestureDetector(
      onTap: () {
        widget.onSearchCompleted(_searchController.text);
        Navigator.pop(context);
      },
      child: Material(
        color: Colors.transparent,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double width = constraints.maxWidth - 32 > 500
                ? 500
                : constraints.maxWidth - 32;
            return Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: position != null ? position.dy - topPadding : topPadding,
                  child: SizedBox(
                    width: width,
                    child: GestureDetector(
                      onTap: () => {},
                      child: glassEnabled
                          ? TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0.92, end: 1.0),
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutBack,
                              builder: (context, scale, child) =>
                                  Transform.scale(
                                scale: scale,
                                child: child,
                              ),
                              child: LiquidGlassSurface(
                                preset: LiquidGlassPreset.bar,
                                borderRadius: BorderRadius.circular(24),
                                child: inputField,
                              ),
                            )
                          : Container(
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: inputField,
                              ),
                            ),
                    ),
                  ),
                )
              ],
            );
          },
        ),
      ),
    );
  }
}