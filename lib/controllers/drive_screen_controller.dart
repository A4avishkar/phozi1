import 'package:flutter/foundation.dart';
import '../models/drive_file.dart';
import '../services/google_oauth2_account_manager.dart';
import '../models/google_account.dart';

class DriveScreenController extends ChangeNotifier {
  List<DriveFile> _files = [];
  List<DriveFile> _filteredFiles = [];
  bool _loading = true;
  List<GoogleAccount> _accounts = [];
  int _currentPage = 0;
  static const int _pageSize = 50;
  
  String _searchQuery = '';
  String _sortBy = 'date'; // 'name', 'date', 'size'
  String _sortOrder = 'desc'; // 'asc', 'desc'
  String? _activeTypeFilter;
  
  bool _showDuplicates = false;
  String? _currentFolderId;
  String? _currentFolderName;
  
  bool _selectionMode = false;
  Set<String> _selectedIds = {};
  
  bool _showSearchBar = false;
  String? _selectedAccountEmail;
  final Set<String> _selectedAccountEmails = <String>{};
  bool _showAccountSection = true;
  bool _isGridView = true;

  // Getters
  List<DriveFile> get files => _files;
  List<DriveFile> get filteredFiles => _filteredFiles;
  bool get loading => _loading;
  List<GoogleAccount> get accounts => _accounts;
  int get currentPage => _currentPage;
  int get pageSize => _pageSize;
  
  String get searchQuery => _searchQuery;
  String get sortBy => _sortBy;
  String get sortOrder => _sortOrder;
  String? get activeTypeFilter => _activeTypeFilter;
  
  bool get showDuplicates => _showDuplicates;
  String? get currentFolderId => _currentFolderId;
  String? get currentFolderName => _currentFolderName;
  
  bool get selectionMode => _selectionMode;
  Set<String> get selectedIds => _selectedIds;
  
  bool get showSearchBar => _showSearchBar;
  String? get selectedAccountEmail => _selectedAccountEmail;
  Set<String> get selectedAccountEmails => _selectedAccountEmails;
  bool get showAccountSection => _showAccountSection;
  bool get isGridView => _isGridView;

  // Pagination logic
  List<DriveFile> get visibleFiles {
    final end = (_currentPage + 1) * _pageSize;
    return _filteredFiles.take(end).toList();
  }

  // Setters
  void setLoading(bool value) {
    _loading = value;
    notifyListeners();
  }

  void setFiles(List<DriveFile> files) {
    _files = files;
    notifyListeners();
  }

  void setAccounts(List<GoogleAccount> accounts) {
    _accounts = accounts;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setShowSearchBar(bool show) {
    _showSearchBar = show;
    notifyListeners();
  }

  void setGridView(bool isGrid) {
    _isGridView = isGrid;
    notifyListeners();
  }
}
