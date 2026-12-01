import 'package:camereon/features/camera/library_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_services.dart';

void main() {
  test('loads a page at a time until a short page', () async {
    final library = FakeLibrary(total: 5);
    final viewModel = LibraryViewModel(library, pageSize: 2);
    addTearDown(viewModel.dispose);
    await viewModel.loadMore();
    expect(viewModel.ids, ['photo-0', 'photo-1']);
    expect(viewModel.done, isFalse);
    await viewModel.loadMore();
    await viewModel.loadMore();
    expect(viewModel.ids, hasLength(5));
    expect(viewModel.done, isTrue);
    await viewModel.loadMore();
    expect(library.pages, 3, reason: 'nothing more to ask for');
  });

  test('a failed page is reported and can be loaded again', () async {
    final library = FakeLibrary(total: 3)..fail = true;
    final viewModel = LibraryViewModel(library);
    addTearDown(viewModel.dispose);
    await viewModel.loadMore();
    expect(viewModel.failed, isTrue);
    expect(viewModel.loading, isFalse);
    library.fail = false;
    await viewModel.loadMore();
    expect(viewModel.failed, isFalse);
    expect(viewModel.ids, hasLength(3));
  });

  test('asks for more only near the end of what is loaded', () async {
    final viewModel = LibraryViewModel(FakeLibrary(total: 300));
    addTearDown(viewModel.dispose);
    await viewModel.loadMore();
    expect(viewModel.needsMore(10), isFalse);
    expect(viewModel.needsMore(100), isTrue);
    final loading = viewModel.loadMore();
    expect(viewModel.needsMore(100), isFalse, reason: 'already loading');
    await loading;
  });
}
