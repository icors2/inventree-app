import "package:flutter/material.dart";
import "package:flutter_tabler_icons/flutter_tabler_icons.dart";

import "package:inventree/inventree/quick_count_labels.dart";
import "package:inventree/inventree/quick_count_messages.dart";
import "package:inventree/inventree/quick_count_plugin_api.dart";
import "package:inventree/l10.dart";
import "package:inventree/widget/stock/quick_count_workbench.dart";

class QuickCountFindPanel extends StatefulWidget {
  const QuickCountFindPanel({super.key, required this.onSelectRow});

  final void Function(QuickCountFindHandoff handoff) onSelectRow;

  @override
  State<QuickCountFindPanel> createState() => _QuickCountFindPanelState();
}

class _QuickCountFindPanelState extends State<QuickCountFindPanel> {
  QuickCountFindSearchType _searchType = QuickCountFindSearchType.part;
  final TextEditingController _queryController = TextEditingController();
  bool _loading = false;
  QuickCountFindResponse? _response;
  String? _searchError;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  String get _fieldLabel => switch (_searchType) {
    QuickCountFindSearchType.part => L10().quickCountFindPartIpn,
    QuickCountFindSearchType.order => L10().orderRefMoSo,
    QuickCountFindSearchType.location => L10().quickCountFindLocationName,
  };

  Future<void> _runSearch() async {
    final String trimmed = _queryController.text.trim();

    if (trimmed.isEmpty) {
      setState(() {
        _searchError = L10().quickCountFindEmptyQuery;
        _response = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _searchError = null;
    });

    try {
      final QuickCountFindResponse data = await postQuickCountFind(
        searchType: _searchType,
        query: trimmed,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _response = data;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _searchError = L10().quickCountFindSearchFailed;
        _response = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  bool _showPartOnRows(QuickCountFindResponse? response) {
    if (response == null || response.results.isEmpty) {
      return false;
    }

    if (_searchType != QuickCountFindSearchType.part) {
      return true;
    }

    final Set<int> partPks = response.results
        .map((row) => row.partPk)
        .toSet();

    return partPks.length > 1;
  }

  @override
  Widget build(BuildContext context) {
    final String findError = _searchError ??
        quickCountFindErrorMessage(
          response: _response,
          searchType: _searchType,
        );
    final bool showPartOnRows = _showPartOnRows(_response);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          L10().quickCountFindIntro,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        SegmentedButton<QuickCountFindSearchType>(
          segments: [
            ButtonSegment(
              value: QuickCountFindSearchType.part,
              label: Text(L10().quickCountFindTabPart),
            ),
            ButtonSegment(
              value: QuickCountFindSearchType.order,
              label: Text(L10().quickCountFindTabOrder),
            ),
            ButtonSegment(
              value: QuickCountFindSearchType.location,
              label: Text(L10().quickCountFindTabLocation),
            ),
          ],
          selected: {_searchType},
          onSelectionChanged: (Set<QuickCountFindSearchType> selected) {
            setState(() {
              _searchType = selected.first;
              _response = null;
              _searchError = null;
            });
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _queryController,
          decoration: InputDecoration(
            labelText: _fieldLabel,
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _runSearch(),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _loading ? null : _runSearch,
          icon: _loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(TablerIcons.search),
          label: Text(L10().quickCountFindSearch),
        ),
        if (findError.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            findError,
            style: TextStyle(
              color: (_response?.results.isNotEmpty ?? false)
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.error,
            ),
          ),
        ],
        if (_response?.truncated == true) ...[
          const SizedBox(height: 8),
          Text(
            L10().quickCountFindTruncated,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        if (_response != null)
          for (final QuickCountFindResultRow row in _response!.results) ...[
            const SizedBox(height: 8),
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  widget.onSelectRow(
                    QuickCountFindHandoff(
                      partPk: row.partPk,
                      partLabel: quickCountPartPrimaryLabel(
                        row.partIpn,
                        row.partName,
                      ),
                      partDescription: row.partDescription,
                      locationId: row.locationPk,
                      locationLabel: row.locationPath.isNotEmpty
                          ? row.locationPath
                          : row.locationName,
                      orderRef: row.orderRef ?? "",
                      systemQuantity: row.quantity,
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              row.locationName,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          Text(
                            row.quantity.toString(),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ],
                      ),
                      if (row.locationPath.isNotEmpty &&
                          row.locationPath != row.locationName)
                        Text(
                          row.locationPath,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      if (showPartOnRows) ...[
                        const SizedBox(height: 4),
                        Text(
                          quickCountPartPrimaryLabel(
                            row.partIpn,
                            row.partName,
                          ),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontWeight: _searchType ==
                                        QuickCountFindSearchType.part
                                    ? FontWeight.w600
                                    : null,
                              ),
                        ),
                        if (row.partDescription.trim().isNotEmpty)
                          Text(
                            row.partDescription,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        row.orderRef?.isNotEmpty == true
                            ? row.orderRef!
                            : L10().quickCountFindNoMoSo,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (row.partPending || row.mock)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Wrap(
                            spacing: 6,
                            children: [
                              if (row.partPending)
                                Chip(
                                  label: Text(L10().quickCountFindPendingBadge),
                                  visualDensity: VisualDensity.compact,
                                ),
                              if (row.mock)
                                Chip(
                                  label: Text(L10().quickCountFindMockBadge),
                                  visualDensity: VisualDensity.compact,
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
      ],
    );
  }
}