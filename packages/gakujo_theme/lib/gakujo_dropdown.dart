import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'gakujo_surfaces.dart';

class GakujoDropdownButton<T> extends StatelessWidget {
  const GakujoDropdownButton({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.isExpanded = false,
  });

  final List<DropdownMenuItem<T>> items;
  final T? value;
  final ValueChanged<T?>? onChanged;
  final bool isExpanded;

  @override
  Widget build(BuildContext context) {
    return _AnchoredDropdown<T>(
      items: items,
      value: value,
      onChanged: onChanged,
      isExpanded: isExpanded,
    );
  }
}

class GakujoDropdownButtonFormField<T> extends DropdownButtonFormField<T> {
  // isExpanded is also kept for the menu builder, so it can't be a super parameter.
  // ignore: use_super_parameters
  GakujoDropdownButtonFormField({
    super.key,
    required List<DropdownMenuItem<T>> items,
    required super.initialValue,
    required super.onChanged,
    super.decoration,
    bool isExpanded = false,
  }) : _items = items,
       _isExpanded = isExpanded,
       super(items: items, isExpanded: isExpanded);

  final List<DropdownMenuItem<T>> _items;
  final bool _isExpanded;

  @override
  FormFieldBuilder<T> get builder => (field) {
    return _AnchoredDropdown<T>(
      items: _items,
      value: field.value,
      onChanged: onChanged == null ? null : field.didChange,
      isExpanded: _isExpanded,
      decoration: decoration.copyWith(errorText: field.errorText),
    );
  };
}

class _AnchoredDropdown<T> extends StatelessWidget {
  const _AnchoredDropdown({
    required this.items,
    required this.value,
    required this.onChanged,
    required this.isExpanded,
    this.decoration,
  });

  final List<DropdownMenuItem<T>> items;
  final T? value;
  final ValueChanged<T?>? onChanged;
  final bool isExpanded;
  final InputDecoration? decoration;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null && items.isNotEmpty;
    final selection = items.where((item) => item.value == value).firstOrNull;
    final theme = Theme.of(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: Builder(
        builder: (context) {
          final fill = isExpanded || decoration != null;
          final label = !fill && selection != null
              ? IndexedStack(
                  index: items.indexOf(selection),
                  children: [for (final item in items) item.child],
                )
              : selection?.child ?? const SizedBox.shrink();
          final row = DefaultTextStyle(
            style: theme.textTheme.titleMedium!.copyWith(
              color: enabled
                  ? theme.colorScheme.onSurface
                  : theme.disabledColor,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: decoration == null ? kMinInteractiveDimension : 24,
              ),
              child: Row(
                mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  if (fill) Expanded(child: label) else label,
                  Icon(
                    LucideIcons.chevronDown,
                    size: 18,
                    color: enabled
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.disabledColor,
                  ),
                ],
              ),
            ),
          );
          return GakujoPopupMenuButton<T>(
            tooltip: '',
            enabled: enabled,
            requestFocus: true,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(maxHeight: 320),
            onSelected: onChanged,
            itemBuilder: (context) => [
              for (final item in items)
                PopupMenuItem<T>(
                  value: item.value,
                  enabled: item.enabled,
                  child: identical(item, selection)
                      ? _SelectedDropdownItem(child: item.child)
                      : item.child,
                ),
            ],
            child: decoration == null
                ? row
                : InputDecorator(
                    decoration: decoration!.copyWith(enabled: enabled),
                    isEmpty: selection == null,
                    isFocused: Focus.of(context).hasFocus,
                    child: row,
                  ),
          );
        },
      ),
    );
  }
}

class _SelectedDropdownItem extends StatefulWidget {
  const _SelectedDropdownItem({required this.child});

  final Widget child;

  @override
  State<_SelectedDropdownItem> createState() => _SelectedDropdownItemState();
}

class _SelectedDropdownItemState extends State<_SelectedDropdownItem> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final focus = Focus.maybeOf(context);
        if (focus != null && focus.canRequestFocus) focus.requestFocus();
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      Semantics(selected: true, child: widget.child);
}
