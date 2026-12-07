import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../icons/centli_icon_catalog.dart';
import 'centli_icon.dart';

/// Picked catalog key, text icon, or explicit auto. A null result is cancel.
class IconPickerResult {
  const IconPickerResult({this.iconKey});

  final String? iconKey;
}

Future<IconPickerResult?> showCentliIconPicker(
  BuildContext context, {
  String? currentIconKey,
  String entityName = '',
  String? categoryKind,
}) {
  return Navigator.of(context).push<IconPickerResult>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) => IconLibraryPage(
        currentIconKey: currentIconKey,
        entityName: entityName,
        categoryKind: categoryKind,
      ),
    ),
  );
}

class IconLibraryPage extends StatefulWidget {
  const IconLibraryPage({
    super.key,
    this.currentIconKey,
    this.entityName = '',
    this.categoryKind,
  });

  final String? currentIconKey;
  final String entityName;
  final String? categoryKind;

  @override
  State<IconLibraryPage> createState() => _IconLibraryPageState();
}

enum _PickerMode { catalog, hanzi }

class _IconLibraryPageState extends State<IconLibraryPage> {
  final _search = TextEditingController();
  late final TextEditingController _hanzi;
  late final String _currentKey;
  late final List<CentliIconGroup> _groups;
  late final List<CentliIconEntry> _allEntries;
  late int _groupIndex;
  _PickerMode _mode = _PickerMode.catalog;
  String? _hanziError;

  @override
  void initState() {
    super.initState();
    _currentKey = _resolveKey(widget.currentIconKey);
    final existingText = parseCentliHanzi(_currentKey);
    _hanzi = TextEditingController(text: existingText ?? '');
    _groups = _groupsForPicker();
    final byKey = <String, CentliIconEntry>{};
    for (final group in _groups) {
      for (final entry in group.entries) {
        byKey.putIfAbsent(entry.key, () => entry);
      }
    }
    _allEntries = byKey.values.toList(growable: false);
    _groupIndex = _initialGroupIndex();
  }

  String _resolveKey(String? key) => resolveCentliIconKey(
    key,
    categoryName: widget.entityName,
    categoryKind: widget.categoryKind,
  );

  List<CentliIconGroup> _groupsForPicker() {
    final groups = centliIconGroups;
    final kind = widget.categoryKind;
    if (kind == null) return groups;
    final curated = centliIconEntriesForDefaultCategory(
      name: widget.entityName,
      kind: kind,
    );
    if (curated.isEmpty) return groups;
    return [
      CentliIconGroup(id: 'curated', title: '当前分类推荐', entries: curated),
      ...groups,
    ];
  }

  int _initialGroupIndex() {
    if (_currentKey.isNotEmpty && !isCentliHanziIcon(_currentKey)) {
      final selectedGroup = _groups.indexWhere(
        (group) => group.entries.any((entry) => entry.key == _currentKey),
      );
      if (selectedGroup >= 0) return selectedGroup;
    }
    if (_groups.first.id == 'curated') return 0;
    if (widget.categoryKind != null) {
      final suggested = centliIconGroupForCategoryName(widget.entityName);
      final suggestedGroup = _groups.indexWhere(
        (group) => group.id == suggested,
      );
      if (suggestedGroup >= 0) return suggestedGroup;
    }
    return 0;
  }

  @override
  void dispose() {
    _search.dispose();
    _hanzi.dispose();
    super.dispose();
  }

  void _pick(String? key) {
    if (key == null) {
      Navigator.pop(context, const IconPickerResult());
      return;
    }
    Navigator.pop(context, IconPickerResult(iconKey: _resolveKey(key)));
  }

  void _applyHanzi() {
    final encoded = encodeCentliHanzi(_hanzi.text);
    if (encoded == null) {
      setState(() => _hanziError = '请输入 1～2 个字符');
      return;
    }
    _pick(encoded);
  }

  void _useNameInitials() {
    if (widget.entityName.trim().isEmpty) {
      setState(() => _hanziError = '请先填写名称');
      return;
    }
    final encoded = encodeCentliHanzi(initialsFromName(widget.entityName));
    if (encoded != null) _pick(encoded);
  }

  List<CentliIconEntry> _matchingEntries(String query) {
    final exact = <CentliIconEntry>[];
    final partial = <CentliIconEntry>[];
    for (final entry in _allEntries) {
      final label = entry.label.toLowerCase();
      if (label == query) {
        exact.add(entry);
      } else if (label.contains(query)) {
        partial.add(entry);
      }
    }
    return [...exact, ...partial];
  }

  Widget _preview() {
    final theme = Theme.of(context);
    final hanzi = parseCentliHanzi(_currentKey);
    final entry = centliIconByKey[_currentKey];
    final canPickCurrent = entry != null || hanzi != null;
    final label =
        entry?.label ??
        (hanzi != null
            ? '文字 · $hanzi'
            : _currentKey.isEmpty
            ? '按名称自动匹配'
            : '原图标不可用，暂以自动显示');

    return CentliSoftCard(
      padding: const EdgeInsets.all(CentliSpacing.section),
      child: Row(
        children: [
          CentliIconChip(
            key: const Key('centli_icon_picker_preview'),
            name: widget.entityName,
            kind: widget.categoryKind,
            iconKey: canPickCurrent ? _currentKey : null,
            size: 44,
            roundedSquare: true,
          ),
          const SizedBox(width: CentliSpacing.section),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('当前图标', style: theme.textTheme.labelMedium),
                const SizedBox(height: CentliSpacing.dense),
                Text(label, style: theme.textTheme.titleSmall),
              ],
            ),
          ),
          if (canPickCurrent)
            TextButton(
              onPressed: () => _pick(_currentKey),
              child: const Text('选用'),
            ),
        ],
      ),
    );
  }

  Widget _catalogControls(String query, int resultCount) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('centli_icon_picker_search'),
          controller: _search,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: '搜索图标',
            hintText: '按名称搜索',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清空搜索',
                    onPressed: () => setState(_search.clear),
                    icon: const Icon(Icons.close_rounded),
                  ),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: CentliSpacing.section),
        if (query.isNotEmpty)
          Semantics(
            liveRegion: true,
            child: Text(
              '全部分组 · $resultCount 个结果',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Widget _modeToggle() => SegmentedButton<_PickerMode>(
    expandedInsets: EdgeInsets.zero,
    showSelectedIcon: false,
    segments: const [
      ButtonSegment(value: _PickerMode.catalog, label: Text('图标库')),
      ButtonSegment(value: _PickerMode.hanzi, label: Text('文字图标')),
    ],
    selected: {_mode},
    onSelectionChanged: (value) {
      FocusScope.of(context).unfocus();
      setState(() => _mode = value.single);
    },
  );

  Widget _groupTile(int index, {required bool vertical}) {
    final selected = _groupIndex == index;
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(vertical ? 14 : 22);
    return Semantics(
      button: true,
      selected: selected,
      label: _groups[index].title,
      child: Material(
        color: selected
            ? scheme.surface.withValues(alpha: 0.92)
            : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: Key('centli_icon_group:$index'),
          borderRadius: radius,
          onTap: () {
            FocusScope.of(context).unfocus();
            if (_groupIndex != index) setState(() => _groupIndex = index);
          },
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: vertical ? 10 : 14,
              vertical: 11,
            ),
            child: Align(
              alignment: vertical
                  ? AlignmentDirectional.centerStart
                  : Alignment.center,
              child: Text(
                _groups[index].title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _verticalGroupRail() {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      key: const Key('centli_icon_group_rail_vertical'),
      width: 228,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow.withValues(alpha: 0.62),
          borderRadius: BorderRadius.circular(22),
        ),
        child: ListView.separated(
          padding: const EdgeInsets.all(10),
          itemCount: _groups.length,
          separatorBuilder: (_, _) => const SizedBox(height: 6),
          itemBuilder: (_, index) => _groupTile(index, vertical: true),
        ),
      ),
    );
  }

  Widget _horizontalGroupRail() => SizedBox(
    key: const Key('centli_icon_group_rail_horizontal'),
    height: 22 + MediaQuery.textScalerOf(context).scale(14) * 1.4,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      itemCount: _groups.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, index) => _groupTile(index, vertical: false),
    ),
  );

  Widget _iconChoice(CentliIconEntry entry, TextStyle labelStyle) =>
      _IconChoice(
        key: ValueKey('centli_icon_choice:${entry.key}'),
        entry: entry,
        selected: _currentKey == entry.key,
        labelStyle: labelStyle,
        onTap: () => _pick(entry.key),
      );

  Widget _desktopBody({
    required bool catalog,
    required String query,
    required int resultCount,
    required List<CentliIconEntry> entries,
    required TextStyle labelStyle,
    required double tileHeight,
  }) => Padding(
    padding: CentliSpacing.pagePadding.copyWith(bottom: CentliSpacing.pageH),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!(catalog && query.isNotEmpty)) ...[
          _preview(),
          const SizedBox(height: CentliSpacing.section),
        ],
        _modeToggle(),
        if (catalog) ...[
          const SizedBox(height: CentliSpacing.section),
          _catalogControls(query, resultCount),
        ],
        const SizedBox(height: CentliSpacing.section),
        Expanded(
          child: catalog
              ? Row(
                  children: [
                    if (query.isEmpty) ...[
                      _verticalGroupRail(),
                      const SizedBox(width: CentliSpacing.item),
                    ],
                    Expanded(
                      child: entries.isEmpty
                          ? const Center(child: Text('没有找到图标，试试更短的关键词。'))
                          : GridView.builder(
                              key: const Key('centli_icon_choice_grid'),
                              padding: const EdgeInsets.only(bottom: 20),
                              itemCount: entries.length,
                              gridDelegate:
                                  SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 202,
                                    mainAxisExtent: tileHeight,
                                    mainAxisSpacing: 8,
                                    crossAxisSpacing: 8,
                                  ),
                              itemBuilder: (_, index) =>
                                  _iconChoice(entries[index], labelStyle),
                            ),
                    ),
                  ],
                )
              : SingleChildScrollView(child: _textIconPanel()),
        ),
      ],
    ),
  );

  Widget _mobileBody({
    required bool catalog,
    required String query,
    required int resultCount,
    required List<CentliIconEntry> entries,
    required TextStyle labelStyle,
    required double tileHeight,
  }) => CustomScrollView(
    key: const Key('centli_icon_picker_mobile_scroll'),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    slivers: [
      SliverPadding(
        padding: CentliSpacing.pagePadding.copyWith(bottom: 12),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!(catalog && query.isNotEmpty)) ...[
                _preview(),
                const SizedBox(height: CentliSpacing.section),
              ],
              _modeToggle(),
              if (catalog) ...[
                const SizedBox(height: CentliSpacing.section),
                _catalogControls(query, resultCount),
              ],
            ],
          ),
        ),
      ),
      if (catalog && query.isEmpty)
        SliverPadding(
          padding: CentliSpacing.pagePadding.copyWith(bottom: 8),
          sliver: SliverToBoxAdapter(child: _horizontalGroupRail()),
        ),
      if (catalog && entries.isNotEmpty)
        SliverPadding(
          padding: CentliSpacing.pagePadding.copyWith(top: 0),
          sliver: SliverGrid.builder(
            key: const Key('centli_icon_choice_grid'),
            itemCount: entries.length,
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 132,
              mainAxisExtent: tileHeight,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemBuilder: (_, index) => _iconChoice(entries[index], labelStyle),
          ),
        )
      else if (catalog)
        const SliverPadding(
          padding: CentliSpacing.pagePadding,
          sliver: SliverToBoxAdapter(
            child: Center(child: Text('没有找到图标，试试更短的关键词。')),
          ),
        )
      else
        SliverPadding(
          padding: CentliSpacing.pagePadding,
          sliver: SliverToBoxAdapter(child: _textIconPanel()),
        ),
    ],
  );

  Widget _textIconPanel() => CentliSoftCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _hanzi,
          maxLength: kCentliHanziMaxChars,
          inputFormatters: [
            LengthLimitingTextInputFormatter(kCentliHanziMaxChars),
          ],
          decoration: InputDecoration(
            labelText: '文字图标（1～2 个字符）',
            hintText: '例如：餐、工资',
            border: const OutlineInputBorder(),
            counterText: '',
            errorText: _hanziError,
          ),
          onChanged: (_) {
            if (_hanziError != null) setState(() => _hanziError = null);
          },
          onSubmitted: (_) => _applyHanzi(),
        ),
        const SizedBox(height: CentliSpacing.item),
        Wrap(
          spacing: CentliSpacing.item,
          runSpacing: CentliSpacing.dense,
          children: [
            FilledButton(onPressed: _applyHanzi, child: const Text('使用')),
            TextButton.icon(
              onPressed: _useNameInitials,
              icon: const Icon(Icons.text_fields_rounded, size: 18),
              label: const Text('用名称首字'),
            ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final catalog = _mode == _PickerMode.catalog;
    final query = _search.text.trim().toLowerCase();
    final entries = query.isEmpty
        ? _groups[_groupIndex].entries
        : _matchingEntries(query);
    const labelSize = 12.0;
    const labelLineHeight = 1.3;
    final labelStyle = Theme.of(context).textTheme.labelLarge!
        .copyWith(fontSize: labelSize, height: labelLineHeight);
    final labelHeight =
        2 *
        (MediaQuery.textScalerOf(context).scale(labelSize) * labelLineHeight)
            .ceilToDouble();
    final tileHeight =
        _IconChoice.iconSize +
        _IconChoice.padding.vertical +
        CentliSpacing.dense +
        labelHeight;

    return CentliGradientScaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '关闭',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close_rounded),
        ),
        title: const Text('图标库'),
        actions: [
          TextButton(onPressed: () => _pick(null), child: const Text('自动')),
          const SizedBox(width: CentliSpacing.item),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: constraints.maxWidth >= 720
                  ? _desktopBody(
                      catalog: catalog,
                      query: query,
                      resultCount: entries.length,
                      entries: entries,
                      labelStyle: labelStyle,
                      tileHeight: tileHeight,
                    )
                  : _mobileBody(
                      catalog: catalog,
                      query: query,
                      resultCount: entries.length,
                      entries: entries,
                      labelStyle: labelStyle,
                      tileHeight: tileHeight,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IconChoice extends StatelessWidget {
  static const iconSize = 50.0;
  static const padding = EdgeInsets.symmetric(horizontal: 4, vertical: 6);

  const _IconChoice({
    super.key,
    required this.entry,
    required this.selected,
    required this.labelStyle,
    required this.onTap,
  });

  final CentliIconEntry entry;
  final bool selected;
  final TextStyle labelStyle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(14);
    return Semantics(
      container: true,
      label: entry.label,
      selected: selected,
      button: true,
      onTap: onTap,
      child: Tooltip(
        message: entry.label,
        excludeFromSemantics: true,
        child: Material(
          color: selected ? scheme.secondaryContainer : scheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: selected ? scheme.primary : scheme.outlineVariant,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            excludeFromSemantics: true,
            borderRadius: radius,
            child: ExcludeSemantics(
              child: Padding(
                padding: padding,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CentliIconChip(
                      name: entry.label,
                      iconKey: entry.key,
                      size: iconSize,
                      roundedSquare: true,
                    ),
                    const SizedBox(height: CentliSpacing.dense),
                    Text(
                      entry.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: labelStyle.copyWith(
                        color: selected
                            ? scheme.onSecondaryContainer
                            : scheme.onSurface,
                        fontWeight: selected ? FontWeight.w700 : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
