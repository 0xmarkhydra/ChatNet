/// The Sovo component set, built only on the tokens in `sovo_tokens.dart`.
///
/// ```dart
/// import 'package:soco/core/widgets/sovo/sovo.dart';
/// ```
///
/// gives screens the tokens plus [SovoButton], [SovoCard], [SovoChip],
/// [SovoListRow], [SovoSheet] / [showSovoSheet], and the page states
/// [SovoEmptyState], [SovoErrorState] and [SovoLoadingState].
/// Every component follows light and dark mode through `context.sovo`.
library;

export '../../theme/sovo_tokens.dart';
export 'sovo_burst.dart';
export 'sovo_button.dart';
export 'sovo_card.dart';
export 'sovo_chip.dart';
export 'sovo_empty_state.dart';
export 'sovo_list_row.dart';
export 'sovo_refresh.dart';
export 'sovo_sheet.dart';
