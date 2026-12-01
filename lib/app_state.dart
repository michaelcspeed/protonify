import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'models.dart';
import 'pass_service.dart';

class AppState {
  final List<Vault> vaults;
  final List<Folder> folders;
  final List<PassItem> items;
  final PassItem? selectedItem;
  final ItemType? selectedCategory; // null = All
  final String? selectedFolderId;   // null = no folder filter
  final String searchQuery;
  final bool loadingVaults;
  final bool loadingItems;
  final String? error;

  const AppState({
    this.vaults = const [],
    this.folders = const [],
    this.items = const [],
    this.selectedItem,
    this.selectedCategory,
    this.selectedFolderId,
    this.searchQuery = '',
    this.loadingVaults = false,
    this.loadingItems = false,
    this.error,
  });

  List<PassItem> get filteredItems {
    var result = items;
    if (selectedCategory != null) {
      result = result.where((i) => i.type == selectedCategory).toList();
    }
    if (selectedFolderId != null) {
      result = result.where((i) => i.folderId == selectedFolderId).toList();
    }
    if (searchQuery.isEmpty) return result;
    final q = searchQuery.toLowerCase();
    return result.where((i) {
      return i.title.toLowerCase().contains(q) ||
          i.displayUsername.toLowerCase().contains(q) ||
          i.displayUrl.toLowerCase().contains(q);
    }).toList();
  }

  /// The vault the currently-selected folder belongs to, if any.
  Vault? get selectedFolderVault {
    if (selectedFolderId == null) return null;
    Folder? f;
    for (final x in folders) {
      if (x.id == selectedFolderId) { f = x; break; }
    }
    if (f == null) return null;
    for (final v in vaults) {
      if (v.shareId == f.shareId) return v;
    }
    return null;
  }

  AppState copyWith({
    List<Vault>? vaults,
    List<Folder>? folders,
    List<PassItem>? items,
    Object? selectedItem = _sentinel,
    Object? selectedCategory = _sentinel,
    Object? selectedFolderId = _sentinel,
    String? searchQuery,
    bool? loadingVaults,
    bool? loadingItems,
    Object? error = _sentinel,
  }) {
    return AppState(
      vaults: vaults ?? this.vaults,
      folders: folders ?? this.folders,
      items: items ?? this.items,
      selectedItem: selectedItem == _sentinel
          ? this.selectedItem
          : selectedItem as PassItem?,
      selectedCategory: selectedCategory == _sentinel
          ? this.selectedCategory
          : selectedCategory as ItemType?,
      selectedFolderId: selectedFolderId == _sentinel
          ? this.selectedFolderId
          : selectedFolderId as String?,
      searchQuery: searchQuery ?? this.searchQuery,
      loadingVaults: loadingVaults ?? this.loadingVaults,
      loadingItems: loadingItems ?? this.loadingItems,
      error: error == _sentinel ? this.error : error as String?,
    );
  }
}

const _sentinel = Object();

class AppStateNotifier extends StateNotifier<AppState> {
  final PassService _svc = PassService();

  AppStateNotifier() : super(const AppState());

  // Bumped by every full sync; results from an older sync are discarded.
  int _loadGen = 0;
  bool _fullSyncRunning = false;

  /// Full sync of every vault. Vaults load in parallel and are merged into
  /// the list as each one arrives, so small vaults show up without waiting
  /// for the biggest one, and an existing list stays usable while it
  /// refreshes (only the very first load shows the skeleton).
  Future<void> loadVaults() async {
    final gen = ++_loadGen;
    _fullSyncRunning = true;
    state = state.copyWith(
      loadingVaults: true,
      loadingItems: state.items.isEmpty,
      error: null,
    );
    try {
      final vaults = await _svc.listVaults();
      if (gen != _loadGen) return;
      state = state.copyWith(vaults: vaults);
      await Future.wait(vaults.map((v) => _loadVault(v, gen)));
      if (gen != _loadGen) return;
      // Drop anything belonging to vaults that no longer exist.
      final ids = vaults.map((v) => v.shareId).toSet();
      state = state.copyWith(
        items: state.items.where((i) => ids.contains(i.shareId)).toList(),
        folders: state.folders.where((f) => ids.contains(f.shareId)).toList(),
        loadingVaults: false,
        loadingItems: false,
      );
    } catch (e) {
      if (gen != _loadGen) return;
      state = state.copyWith(loadingVaults: false, loadingItems: false, error: e.toString());
    } finally {
      if (gen == _loadGen) _fullSyncRunning = false;
    }
  }

  /// Fetches one vault's items and folders and merges them into the state.
  Future<void> _loadVault(Vault v, int gen) async {
    final itemsF = _svc.listItems(v.name);
    final foldersF = _svc.listFolders(v.name).then<List<Folder>?>((f) => f).catchError((_) => null);
    final items = await itemsF;
    final folders = await foldersF;
    if (gen != _loadGen) return;
    final sel = state.selectedItem;
    state = state.copyWith(
      items: _sortedItems([...state.items.where((i) => i.shareId != v.shareId), ...items]),
      folders: folders == null
          ? null
          : ([...state.folders.where((f) => f.shareId != v.shareId), ...folders]
            ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()))),
      loadingItems: false,
      // Keep the open item pointing at its refreshed copy.
      selectedItem: sel != null && sel.shareId == v.shareId
          ? items.where((i) => i.id == sel.id).firstOrNull
          : sel,
    );
  }

  static List<PassItem> _sortedItems(List<PassItem> items) =>
      items..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

  /// Re-syncs a single vault after a change, instead of all of them.
  Future<void> reloadVault({String? shareId, String? name}) async {
    final v = state.vaults.where((v) => v.shareId == shareId || v.name == name).firstOrNull;
    // A full sync in flight may hold results from before the change; restart it.
    if (v == null || _fullSyncRunning) return loadVaults();
    final gen = _loadGen;
    state = state.copyWith(loadingVaults: true);
    try {
      await _loadVault(v, gen);
    } catch (_) {
      // The change itself succeeded; the list catches up on the next sync.
    } finally {
      if (gen == _loadGen) state = state.copyWith(loadingVaults: false);
    }
  }

  /// Re-reads only the folder list of one vault (fast).
  Future<void> _reloadFolders({String? shareId, String? name}) async {
    final v = state.vaults.where((v) => v.shareId == shareId || v.name == name).firstOrNull;
    if (v == null) return loadVaults();
    final folders = await _svc.listFolders(v.name);
    state = state.copyWith(
      folders: [...state.folders.where((f) => f.shareId != v.shareId), ...folders]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
    );
  }

  /// Re-reads a single item after it changed. Falls back to re-syncing its
  /// vault if the item can't be read on its own.
  Future<void> _refreshItem(PassItem item) async {
    try {
      final fresh = await _svc.viewItem(shareId: item.shareId, itemId: item.id);
      // Don't lose the folder if the single-item view doesn't report it.
      if (item.folderId != null && fresh.folderId == null) {
        await reloadVault(shareId: item.shareId);
        return;
      }
      state = state.copyWith(
        items: _sortedItems([...state.items.where((i) => i.id != item.id), fresh]),
        selectedItem: state.selectedItem?.id == item.id ? fresh : state.selectedItem,
      );
    } catch (_) {
      await reloadVault(shareId: item.shareId);
    }
  }

  void selectCategory(ItemType? category) {
    if (state.loadingItems) return;
    state = state.copyWith(
      selectedCategory: category,
      selectedFolderId: null,
      selectedItem: null,
    );
  }

  void selectFolder(String? folderId) {
    if (state.loadingItems) return;
    state = state.copyWith(
      selectedFolderId: folderId,
      selectedCategory: null,
      selectedItem: null,
    );
  }

  void selectItem(PassItem? item) {
    if (state.loadingItems) return;
    state = state.copyWith(selectedItem: item);
  }

  void setSearch(String q) {
    state = state.copyWith(searchQuery: q);
  }

  Future<void> trashItem(PassItem item) async {
    await _svc.trashItem(shareId: item.shareId, itemId: item.id);
    final updated = state.items.where((i) => i.id != item.id).toList();
    // Only clear the selection if it is the item that just went away.
    state = state.selectedItem?.id == item.id
        ? state.copyWith(items: updated, selectedItem: null)
        : state.copyWith(items: updated);
  }

  Future<void> untrashItem(PassItem item) async {
    await _svc.untrashItem(shareId: item.shareId, itemId: item.id);
    await _refreshItem(item);
  }

  Future<void> deleteItem(PassItem item) async {
    await _svc.deleteItem(shareId: item.shareId, itemId: item.id);
    final updated = state.items.where((i) => i.id != item.id).toList();
    // Only clear the selection if it is the item that just went away.
    state = state.selectedItem?.id == item.id
        ? state.copyWith(items: updated, selectedItem: null)
        : state.copyWith(items: updated);
  }

  Future<void> updateItem({
    required PassItem item,
    required Map<String, String> fields,
  }) async {
    await _svc.updateItem(
      shareId: item.shareId,
      itemId: item.id,
      fields: fields,
    );
    await _refreshItem(item);
  }

  Future<void> createLogin({
    required String vaultName,
    required String title,
    String? email,
    String? username,
    String? password,
    String? url,
    String? folderId,
  }) async {
    await _svc.createLogin(
      vaultName: vaultName,
      title: title,
      email: email,
      username: username,
      password: password,
      url: url,
      folderId: folderId,
    );
  }

  Future<void> createNote({
    required String vaultName,
    required String title,
    String? note,
    String? folderId,
  }) async {
    await _svc.createNote(
      vaultName: vaultName,
      title: title,
      note: note,
      folderId: folderId,
    );
  }

  Future<void> createWifi({
    required String vaultName,
    required String title,
    String? ssid,
    String? password,
    String? security,
    String? note,
    String? folderId,
  }) async {
    await _svc.createWifi(
      vaultName: vaultName,
      title: title,
      ssid: ssid,
      password: password,
      security: security,
      note: note,
      folderId: folderId,
    );
  }

  Future<void> createCreditCard({
    required String vaultName,
    required String title,
    String? cardholderName,
    String? number,
    String? cvv,
    String? expirationDate,
    String? pin,
    String? note,
    String? folderId,
  }) async {
    await _svc.createCreditCard(
      vaultName: vaultName,
      title: title,
      cardholderName: cardholderName,
      number: number,
      cvv: cvv,
      expirationDate: expirationDate,
      pin: pin,
      note: note,
      folderId: folderId,
    );
  }

  // ── Folder operations ───────────────────────────────────────────────────

  Future<void> createFolder({
    required String vaultName,
    required String name,
  }) async {
    await _svc.createFolder(vaultName: vaultName, name: name);
    await _reloadFolders(name: vaultName);
  }

  Future<void> renameFolder({
    required Folder folder,
    required String newName,
  }) async {
    await _svc.renameFolder(
      shareId: folder.shareId,
      folderId: folder.id,
      name: newName,
    );
    await _reloadFolders(shareId: folder.shareId);
  }

  Future<void> deleteFolder(Folder folder) async {
    await _svc.deleteFolder(shareId: folder.shareId, folderId: folder.id);
    if (state.selectedFolderId == folder.id) {
      state = state.copyWith(selectedFolderId: null);
    }
    await reloadVault(shareId: folder.shareId);
  }

  Future<void> moveItemToFolder({
    required PassItem item,
    required String? folderId,
  }) async {
    await _svc.moveItemToFolder(
      shareId: item.shareId,
      itemId: item.id,
      folderId: folderId,
    );
    await reloadVault(shareId: item.shareId);
  }
}

final appStateProvider =
    StateNotifierProvider<AppStateNotifier, AppState>((ref) {
  return AppStateNotifier();
});
