/// Core UI package for Airo
///
/// Contains theme, design primitives, and shared widgets.
library;

// Theme & Tokens
export 'src/theme/airo_effects.dart';
export 'src/theme/airo_domain.dart';
export 'src/theme/airo_motion.dart';
export 'src/theme/airo_theme_tokens.dart';
export 'src/theme/airo_visual_tokens.dart';
export 'src/theme/airo_colors.dart';
export 'src/theme/airo_display_profile.dart';
export 'src/theme/airo_display_scale.dart';
export 'src/theme/airo_spacing.dart';
export 'src/theme/airo_typography.dart';
export 'src/theme/app_theme_definition.dart';
export 'src/theme/app_theme_id.dart';
export 'src/theme/airo_theme.dart';
export 'src/theme/bedtime_theme.dart';

// Widgets
export 'src/widgets/airo_badge.dart';
export 'src/widgets/airo_ambient.dart';
export 'src/widgets/airo_channel_artwork.dart';
export 'src/widgets/airo_channel_card.dart';
export 'src/widgets/airo_cover_art.dart';
export 'src/widgets/airo_entrance.dart';
export 'src/widgets/airo_glass.dart';
export 'src/widgets/airo_rail.dart';
export 'src/widgets/airo_rail_card.dart';
export 'src/widgets/airo_skeleton.dart';
export 'src/widgets/airo_theme_picker.dart';
export 'src/widgets/media_card.dart';
export 'src/widgets/airo_text_field.dart';
export 'src/widgets/app_button.dart';
export 'src/widgets/app_card.dart';
export 'src/widgets/draft_confirm_card.dart';
export 'src/widgets/airo_network_image.dart';
export 'src/widgets/loading_indicator.dart';
export 'src/widgets/airo_repaint_island.dart';
export 'src/widgets/airo_lazy_list.dart';
export 'src/widgets/error_view.dart';
export 'src/widgets/empty_state_widget.dart';
export 'src/widgets/airo_responsive_scaffold.dart';
export 'src/widgets/tv_focus_manager.dart';
export 'src/widgets/tv_focus_region.dart';
export 'src/widgets/tv_focusable.dart';
export 'src/widgets/tv_overscan_safe_area.dart';
export 'src/widgets/tv_long_press_ok_hint.dart';

// Frame pace (high refresh rate + 8.33 ms budget)
export 'src/frame/airo_frame_pace.dart';

// Motion
export 'src/motion/airo_stream_glow.dart';
export 'src/motion/airo_swipe_tabs.dart';

// Adaptive UI
export 'src/adaptive/adaptive_ui_models.dart';
export 'src/adaptive/airo_fold.dart';
export 'src/adaptive/airo_memory_pressure_observer.dart';

// Voice
export 'src/voice/airo_voice.dart';
