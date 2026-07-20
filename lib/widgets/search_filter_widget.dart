import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class SearchFilterWidget extends StatefulWidget {
  final Function(String) onSearchChanged;
  final Function(FilterOptions) onFiltersChanged;
  final FilterOptions currentFilters;
  final bool showAdvancedFilters;

  const SearchFilterWidget({
    super.key,
    required this.onSearchChanged,
    required this.onFiltersChanged,
    required this.currentFilters,
    this.showAdvancedFilters = false,
  });

  @override
  State<SearchFilterWidget> createState() => _SearchFilterWidgetState();
}

class _SearchFilterWidgetState extends State<SearchFilterWidget> {
  late TextEditingController _searchController;
  late FilterOptions _filters;
  bool _showAdvancedFilters = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _filters = widget.currentFilters;
    _showAdvancedFilters = widget.showAdvancedFilters;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Search bar
        _buildSearchBar(),
        
        // Filter chips
        _buildFilterChips(),
        
        // Advanced filters
        if (_showAdvancedFilters) _buildAdvancedFilters(),
        
        // Toggle advanced filters button
        if (!_showAdvancedFilters) _buildToggleButton(),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Container(
      margin: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey[100],
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: TextField(
        controller: _searchController,
        onChanged: widget.onSearchChanged,
        decoration: InputDecoration(
          hintText: 'Search photos and videos...',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _searchController.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _searchController.clear();
                    widget.onSearchChanged('');
                  },
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _FilterChip(
            label: 'All',
            isSelected: _filters.mediaType == MediaType.all,
            onTap: () => _updateFilter(MediaType.all),
          ),
          const SizedBox(width: 8),
          _FilterChip(
            label: 'Photos',
            isSelected: _filters.mediaType == MediaType.photo,
            onTap: () => _updateFilter(MediaType.photo),
          ),
          const SizedBox(width: 8),
          _FilterChip(
            label: 'Videos',
            isSelected: _filters.mediaType == MediaType.video,
            onTap: () => _updateFilter(MediaType.video),
          ),
          const SizedBox(width: 8),
          if (_filters.dateRange != null) ...[
            _FilterChip(
              label: 'Date Range',
              isSelected: true,
              onTap: () => _showDateRangePicker(),
              showRemoveButton: true,
              onRemove: () => _removeDateRange(),
            ),
            const SizedBox(width: 8),
          ],
          if (_filters.minFileSize > 0 || _filters.maxFileSize < double.infinity) ...[
            _FilterChip(
              label: 'Size Filter',
              isSelected: true,
              onTap: () => _showSizeFilterDialog(),
              showRemoveButton: true,
              onRemove: () => _removeSizeFilter(),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildAdvancedFilters() {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.tune, size: 20),
              const SizedBox(width: 8),
              const Text(
                'Advanced Filters',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() {
                    _showAdvancedFilters = false;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          
          // Date range picker
          _buildDateRangeSection(),
          const SizedBox(height: 16),
          
          // File size filter
          _buildFileSizeSection(),
          const SizedBox(height: 16),
          
          // Sort options
          _buildSortSection(),
        ],
      ),
    );
  }

  Widget _buildDateRangeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Date Range',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _DateButton(
                label: 'From',
                date: _filters.dateRange?.start,
                onTap: () => _selectDate(true),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _DateButton(
                label: 'To',
                date: _filters.dateRange?.end,
                onTap: () => _selectDate(false),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFileSizeSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'File Size',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Min Size (MB)',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                onChanged: (value) {
                  final size = double.tryParse(value) ?? 0;
                  _filters = _filters.copyWith(minFileSize: size);
                },
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: TextField(
                decoration: const InputDecoration(
                  labelText: 'Max Size (MB)',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                onChanged: (value) {
                  final size = double.tryParse(value) ?? double.infinity;
                  _filters = _filters.copyWith(maxFileSize: size);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSortSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Sort By',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: SortOption.values.map((option) {
            return ChoiceChip(
              label: Text(option.displayName),
              selected: _filters.sortBy == option,
              onSelected: (selected) {
                if (selected) {
                  _filters = _filters.copyWith(sortBy: option);
                  widget.onFiltersChanged(_filters);
                }
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildToggleButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: TextButton.icon(
        onPressed: () {
          setState(() {
            _showAdvancedFilters = true;
          });
        },
        icon: const Icon(Icons.tune),
        label: const Text('Advanced Filters'),
      ),
    );
  }

  void _updateFilter(MediaType mediaType) {
    _filters = _filters.copyWith(mediaType: mediaType);
    widget.onFiltersChanged(_filters);
  }

  void _showDateRangePicker() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _filters.dateRange,
    );
    
    if (picked != null) {
      _filters = _filters.copyWith(dateRange: picked);
      widget.onFiltersChanged(_filters);
    }
  }

  void _removeDateRange() {
    _filters = _filters.copyWith(dateRange: null);
    widget.onFiltersChanged(_filters);
  }

  void _selectDate(bool isStart) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart 
          ? (_filters.dateRange?.start ?? DateTime.now())
          : (_filters.dateRange?.end ?? DateTime.now()),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    
    if (picked != null) {
      if (isStart) {
        _filters = _filters.copyWith(
          dateRange: DateTimeRange(
            start: picked,
            end: _filters.dateRange?.end ?? picked,
          ),
        );
      } else {
        _filters = _filters.copyWith(
          dateRange: DateTimeRange(
            start: _filters.dateRange?.start ?? picked,
            end: picked,
          ),
        );
      }
      widget.onFiltersChanged(_filters);
    }
  }

  void _showSizeFilterDialog() {
    // This could show a more detailed size filter dialog
    // For now, just toggle the advanced filters
    setState(() {
      _showAdvancedFilters = true;
    });
  }

  void _removeSizeFilter() {
    _filters = _filters.copyWith(
      minFileSize: 0,
      maxFileSize: double.infinity,
    );
    widget.onFiltersChanged(_filters);
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final bool showRemoveButton;
  final VoidCallback? onRemove;

  const _FilterChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.showRemoveButton = false,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected 
              ? Theme.of(context).primaryColor
              : Colors.grey[200],
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.black87,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (showRemoveButton && onRemove != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: onRemove,
                child: Icon(
                  Icons.close,
                  size: 16,
                  color: isSelected ? Colors.white : Colors.grey[600],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DateButton extends StatelessWidget {
  final String label;
  final DateTime? date;
  final VoidCallback onTap;

  const _DateButton({
    required this.label,
    required this.date,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey[300]!),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[600],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              date != null 
                  ? DateFormat('MMM dd, yyyy').format(date!)
                  : 'Select date',
              style: TextStyle(
                fontSize: 14,
                fontWeight: date != null ? FontWeight.w600 : FontWeight.w400,
                color: date != null ? Colors.black87 : Colors.grey[500],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Data classes for filters
class FilterOptions {
  final MediaType mediaType;
  final DateTimeRange? dateRange;
  final double minFileSize;
  final double maxFileSize;
  final SortOption sortBy;

  const FilterOptions({
    this.mediaType = MediaType.all,
    this.dateRange,
    this.minFileSize = 0,
    this.maxFileSize = double.infinity,
    this.sortBy = SortOption.dateCreated,
  });

  FilterOptions copyWith({
    MediaType? mediaType,
    DateTimeRange? dateRange,
    double? minFileSize,
    double? maxFileSize,
    SortOption? sortBy,
  }) {
    return FilterOptions(
      mediaType: mediaType ?? this.mediaType,
      dateRange: dateRange ?? this.dateRange,
      minFileSize: minFileSize ?? this.minFileSize,
      maxFileSize: maxFileSize ?? this.maxFileSize,
      sortBy: sortBy ?? this.sortBy,
    );
  }
}

enum MediaType {
  all,
  photo,
  video,
}

enum SortOption {
  dateCreated,
  dateModified,
  fileName,
  fileSize,
  dimensions,
}

extension SortOptionExtension on SortOption {
  String get displayName {
    switch (this) {
      case SortOption.dateCreated:
        return 'Date Created';
      case SortOption.dateModified:
        return 'Date Modified';
      case SortOption.fileName:
        return 'File Name';
      case SortOption.fileSize:
        return 'File Size';
      case SortOption.dimensions:
        return 'Dimensions';
    }
  }
}
