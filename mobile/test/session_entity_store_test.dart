import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/features/contacts/state/entity_store_providers.dart';

void main() {
  test(
    'entity store follows the api generation and is disposed with the scope',
    () {
      final api = DemoApi();
      final container = ProviderContainer(
        overrides: [apiProvider.overrideWithValue(api)],
      );
      final holder = container.read(sessionEntityStoreProvider);
      final first = holder.current;
      expect(identical(holder.current, first), isTrue);

      api.generation++;
      final second = holder.current;
      expect(identical(second, first), isFalse);
      expect(() => first.watch(() {}), throwsA(anything));

      container.dispose();
      expect(() => second.watch(() {}), throwsA(anything));
    },
  );
}
