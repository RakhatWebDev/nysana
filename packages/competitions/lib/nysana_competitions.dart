/// The Competitions section of Nysana Live: public tournaments with their
/// qualification, bracket and final places, and the athlete's own
/// «я в турнире» view tied to their Nysana ID. Reads only the public
/// snapshots (and, for a signed-in person, which entries are theirs).
library;

export 'l10n/generated/nysana_competitions_localizations.dart';
export 'src/data/competitions_repository.dart';
export 'src/data/media_feed.dart';
export 'src/data/models.dart';
export 'src/data/records.dart';
export 'src/data/supabase_competitions_repository.dart';
export 'src/data/votes.dart';
export 'src/providers.dart';
export 'src/view/match_card.dart';
export 'src/view/media_moments.dart';
export 'src/view/my_tournament.dart';
export 'src/view/performance_story.dart';
export 'src/view/program_view.dart';
export 'src/view/record_pace.dart';
export 'src/widgets/labels.dart';
export 'src/widgets/league_widgets.dart';
export 'src/widgets/match_card_page.dart';
export 'src/widgets/media_texts.dart';
export 'src/widgets/scoreboard_image.dart';
export 'src/widgets/my_program_card.dart';
export 'src/widgets/performance_story_card.dart';
export 'src/widgets/program_widgets.dart';
export 'src/widgets/records_widgets.dart';
export 'src/widgets/story_image.dart';
export 'src/widgets/trophies_card.dart';
export 'src/widgets/vote_widgets.dart';
