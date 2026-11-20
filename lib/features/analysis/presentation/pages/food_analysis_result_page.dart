import 'dart:io';
import 'dart:ui';

import 'package:ai_food_analyzer/core/router/app_router.dart';
import 'package:ai_food_analyzer/core/theme/app_colors.dart';
import 'package:ai_food_analyzer/core/widgets/premium_action_button.dart';
import 'package:ai_food_analyzer/core/widgets/premium_screen_background.dart';
import 'package:ai_food_analyzer/core/widgets/staggered_reveal.dart';
import 'package:ai_food_analyzer/features/analysis/domain/entities/food_analysis.dart';
import 'package:ai_food_analyzer/features/analysis/domain/errors/food_analysis_exception.dart';
import 'package:ai_food_analyzer/features/analysis/domain/repositories/food_analysis_repository.dart';
import 'package:ai_food_analyzer/features/analysis/presentation/providers/food_analysis_providers.dart';
import 'package:ai_food_analyzer/features/history/domain/entities/saved_food_analysis.dart';
import 'package:ai_food_analyzer/features/history/presentation/providers/history_providers.dart';
import 'package:ai_food_analyzer/features/premium/presentation/providers/premium_purchase_provider.dart';
import 'package:ai_food_analyzer/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';

class FoodAnalysisResultArguments {
  const FoodAnalysisResultArguments({
    required this.imagePath,
    required this.analysis,
    this.initiallySaved = false,
    this.autoSave = false,
  });

  final String imagePath;
  final FoodAnalysis analysis;
  final bool initiallySaved;
  final bool autoSave;
}

class FoodAnalysisResultPage extends ConsumerStatefulWidget {
  const FoodAnalysisResultPage({required this.arguments, super.key});

  final FoodAnalysisResultArguments arguments;

  @override
  ConsumerState<FoodAnalysisResultPage> createState() =>
      _FoodAnalysisResultPageState();
}

class _FoodAnalysisResultPageState
    extends ConsumerState<FoodAnalysisResultPage> {
  late final SaveAnalysisRequest _saveRequest;
  bool _isReanalyzing = false;
  bool _isSharing = false;
  bool _isUpdatingConsumption = false;
  late bool _isConsumed;
  Object? _correctionError;
  final ScreenshotController _reportController = ScreenshotController();

  @override
  void initState() {
    super.initState();
    _saveRequest = SaveAnalysisRequest(
      analysis: widget.arguments.analysis,
      imagePath: widget.arguments.imagePath,
    );
    _isConsumed =
        widget.arguments.analysis is SavedFoodAnalysis &&
        (widget.arguments.analysis as SavedFoodAnalysis).isConsumed;
    if (!widget.arguments.initiallySaved && widget.arguments.autoSave) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _saveResult(showConfirmation: false);
      });
    }
  }

  void _leaveResult() {
    if (widget.arguments.initiallySaved && context.canPop()) {
      context.pop();
      return;
    }
    context.go(AppRoutes.home);
  }

  Future<void> _markAsConsumed() async {
    if (_isUpdatingConsumption || _isConsumed) return;
    setState(() => _isUpdatingConsumption = true);
    try {
      final existing = widget.arguments.analysis;
      final saveProvider = saveAnalysisProvider(_saveRequest);
      final savedId = existing is SavedFoodAnalysis
          ? existing.id
          : ref.read(saveProvider).isLoading
          ? await ref.read(saveProvider.future)
          : await ref.read(saveProvider.notifier).save();
      if (savedId == null) return;
      await ref
          .read(analysisHistoryRepositoryProvider)
          .setConsumed(savedId, isConsumed: true);
      ref.invalidate(analysisHistoryProvider);
      if (!mounted) return;
      setState(() => _isConsumed = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).mealAddedToTracker),
        ),
      );
    } finally {
      if (mounted) setState(() => _isUpdatingConsumption = false);
    }
  }

  Future<void> _saveResult({bool showConfirmation = true}) async {
    final savedId = await ref
        .read(saveAnalysisProvider(_saveRequest).notifier)
        .save();
    if (savedId != null && mounted && showConfirmation) {
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.analysisSaved)));
    }
  }

  Future<void> _editAndReanalyze() async {
    if (_isReanalyzing) return;
    final correction = await showModalBottomSheet<FoodAnalysisCorrection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _CorrectionSheet(
        initialIngredients: widget.arguments.analysis.foodName,
        initialServing: widget.arguments.analysis.servingDescription,
      ),
    );
    if (correction == null || !mounted) return;

    setState(() {
      _isReanalyzing = true;
      _correctionError = null;
    });
    try {
      final analysis = await ref
          .read(foodAnalysisRepositoryProvider)
          .analyzeFood(widget.arguments.imagePath, correction: correction);
      if (mounted) {
        context.go(
          AppRoutes.result,
          extra: FoodAnalysisResultArguments(
            imagePath: widget.arguments.imagePath,
            analysis: analysis,
          ),
        );
      }
    } on Object catch (error) {
      if (mounted) setState(() => _correctionError = error);
    } finally {
      if (mounted) setState(() => _isReanalyzing = false);
    }
  }

  Future<void> _shareReport({required bool asPdf}) async {
    if (_isSharing) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _isSharing = true);
    try {
      await HapticFeedback.selectionClick();
      final image = await _reportController.capture(pixelRatio: 2.5);
      if (image == null) throw StateError('Report capture failed');
      final directory = await getTemporaryDirectory();
      final safeName = widget.arguments.analysis.foodName
          .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '-')
          .replaceAll(RegExp(r'^-|-$'), '')
          .toLowerCase();
      final baseName = safeName.isEmpty ? 'food-analysis' : safeName;
      late final String path;
      if (asPdf) {
        final document = pw.Document();
        final reportImage = pw.MemoryImage(image);
        document.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(28),
            build: (_) =>
                pw.Center(child: pw.Image(reportImage, fit: pw.BoxFit.contain)),
          ),
        );
        path = '${directory.path}/$baseName-report.pdf';
        await File(path).writeAsBytes(await document.save(), flush: true);
      } else {
        path = '${directory.path}/$baseName-report.png';
        await File(path).writeAsBytes(image, flush: true);
      }
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path)],
          title:
              '${widget.arguments.analysis.foodName} · ${l10n.premiumReport}',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.reportShareFailed)));
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _showShareOptions() async {
    final l10n = AppLocalizations.of(context);
    final format = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.shareReport,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 18),
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: Text(l10n.shareAsImage),
                onTap: () => Navigator.pop(context, 'image'),
              ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_outlined),
                title: Text(l10n.shareAsPdf),
                onTap: () => Navigator.pop(context, 'pdf'),
              ),
            ],
          ),
        ),
      ),
    );
    if (format != null && mounted) {
      await _shareReport(asPdf: format == 'pdf');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final analysis = widget.arguments.analysis;
    final isPremium = ref.watch(premiumEntitlementProvider).value == true;
    final saveState = widget.arguments.initiallySaved
        ? const AsyncData<int?>(0)
        : ref.watch(saveAnalysisProvider(_saveRequest));
    final isSaved = widget.arguments.initiallySaved || saveState.value != null;

    return PopScope(
      canPop: widget.arguments.initiallySaved,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _leaveResult();
      },
      child: Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          title: Text(
            l10n.resultTitle,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          leading: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: IconButton.filledTonal(
              onPressed: _leaveResult,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ),
          actions: [
            if (isPremium)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: IconButton.filledTonal(
                  tooltip: l10n.shareReport,
                  onPressed: _isSharing ? null : _showShareOptions,
                  icon: _isSharing
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.ios_share_rounded),
                ),
              ),
            if (analysis.needsIngredientConfirmation &&
                !widget.arguments.initiallySaved)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: IconButton.filledTonal(
                  tooltip: l10n.editAndReanalyze,
                  onPressed: _isReanalyzing ? null : _editAndReanalyze,
                  icon: _isReanalyzing
                      ? const SizedBox.square(
                          dimension: 19,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.edit_rounded),
                ),
              ),
          ],
        ),
        body: PremiumScreenBackground(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPadding = constraints.maxWidth >= 600
                  ? 32.0
                  : 20.0;

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  8,
                  horizontalPadding,
                  32,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StaggeredReveal(
                          child: _CaloriesCard(
                            label: l10n.estimatedCalories,
                            value: l10n.calorieRangeValue(
                              analysis.minimumEstimatedCalories,
                              analysis.maximumEstimatedCalories,
                            ),
                            estimate: l10n.centralCalorieEstimate(
                              analysis.calories,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        StaggeredReveal(
                          delay: const Duration(milliseconds: 90),
                          child: _MealImage(
                            imagePath: widget.arguments.imagePath,
                          ),
                        ),
                        const SizedBox(height: 16),
                        StaggeredReveal(
                          delay: const Duration(milliseconds: 180),
                          child: _FoodIdentityCard(
                            name: analysis.foodName,
                            serving: analysis.servingDescription,
                            confidenceLabel: l10n.confidenceLabel,
                            confidenceValue: l10n.confidenceValue(
                              analysis.confidencePercent,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        StaggeredReveal(
                          delay: const Duration(milliseconds: 230),
                          child: isPremium
                              ? Screenshot(
                                  controller: _reportController,
                                  child: _PremiumReportCard(
                                    analysis: analysis,
                                    suggestions: _healthierSuggestions(
                                      l10n,
                                      analysis,
                                    ),
                                  ),
                                )
                              : _LockedReportCard(
                                  onUpgrade: () =>
                                      context.push(AppRoutes.premium),
                                ),
                        ),
                        if (_correctionError != null) ...[
                          const SizedBox(height: 12),
                          _SaveError(
                            message: _analysisErrorMessage(
                              l10n,
                              _correctionError,
                            ),
                            retryLabel: l10n.tryAgain,
                            onRetry: _editAndReanalyze,
                          ),
                        ],
                        const SizedBox(height: 20),
                        StaggeredReveal(
                          delay: const Duration(milliseconds: 260),
                          child: Text(
                            l10n.nutritionSummaryTitle,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        StaggeredReveal(
                          delay: const Duration(milliseconds: 320),
                          child: LayoutBuilder(
                            builder: (context, cardConstraints) {
                              const spacing = 12.0;
                              final cardWidth =
                                  (cardConstraints.maxWidth - (spacing * 2)) /
                                  3;

                              return Wrap(
                                spacing: spacing,
                                runSpacing: spacing,
                                children: [
                                  _NutrientCard(
                                    width: cardWidth,
                                    icon: Icons.fitness_center_rounded,
                                    color: const Color(0xFF2F9E76),
                                    label: l10n.proteinLabel,
                                    value: l10n.gramValue(
                                      analysis.proteinGrams,
                                    ),
                                  ),
                                  _NutrientCard(
                                    width: cardWidth,
                                    icon: Icons.grain_rounded,
                                    color: const Color(0xFFE49B3F),
                                    label: l10n.carbsLabel,
                                    value: l10n.gramValue(analysis.carbsGrams),
                                  ),
                                  _NutrientCard(
                                    width: cardWidth,
                                    icon: Icons.water_drop_rounded,
                                    color: const Color(0xFFD46A7E),
                                    label: l10n.fatLabel,
                                    value: l10n.gramValue(analysis.fatGrams),
                                  ),
                                  _NutrientCard(
                                    width: cardWidth,
                                    icon: Icons.eco_rounded,
                                    color: const Color(0xFF5B8FD3),
                                    label: l10n.fiberLabel,
                                    value: l10n.gramValue(analysis.fiberGrams),
                                  ),
                                  _NutrientCard(
                                    width: cardWidth,
                                    icon: Icons.cake_outlined,
                                    color: const Color(0xFF9B6BC2),
                                    label: l10n.sugarLabel,
                                    value: l10n.gramValue(analysis.sugarGrams),
                                  ),
                                  _NutrientCard(
                                    width: cardWidth,
                                    icon: Icons.science_outlined,
                                    color: const Color(0xFF4C93A8),
                                    label: l10n.sodiumLabel,
                                    value: l10n.milligramValue(
                                      analysis.sodiumMilligrams,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                        _AnalysisHighlights(
                          healthLabel: l10n.healthScoreLabel,
                          healthValue: l10n.healthScoreValue(
                            analysis.healthScore,
                          ),
                          weightLabel: l10n.servingWeightLabel,
                          weightValue: l10n.gramValue(
                            analysis.servingWeightGrams,
                          ),
                        ),
                        if (analysis.detectedFoods.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          _DetectedFoodsCard(
                            title: l10n.detectedFoodsTitle,
                            foods: analysis.detectedFoods,
                          ),
                        ],
                        if (analysis.warnings.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          _WarningsCard(
                            title: l10n.warningsTitle,
                            warnings: analysis.warnings,
                          ),
                        ],
                        const SizedBox(height: 20),
                        _DescriptionCard(description: analysis.description),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 17,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.analysisDisclaimer,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        PremiumActionButton(
                          onPressed: _isConsumed || _isUpdatingConsumption
                              ? null
                              : _markAsConsumed,
                          loading: _isUpdatingConsumption,
                          icon: _isConsumed
                              ? Icons.check_circle_rounded
                              : Icons.restaurant_rounded,
                          label: _isConsumed
                              ? l10n.mealAlreadyTracked
                              : l10n.iAteThisMeal,
                        ),
                        const SizedBox(height: 12),
                        PremiumActionButton(
                          onPressed: () => context.go(AppRoutes.home),
                          secondary: true,
                          icon: Icons.add_a_photo_rounded,
                          label: l10n.analyzeAnotherMeal,
                          height: 62,
                        ),
                        if (saveState.hasError && !isSaved) ...[
                          const SizedBox(height: 12),
                          _SaveError(
                            message: l10n.saveAnalysisFailed,
                            retryLabel: l10n.tryAgain,
                            onRetry: () => _saveResult(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  List<String> _healthierSuggestions(
    AppLocalizations l10n,
    FoodAnalysis analysis,
  ) {
    final suggestions = <String>[];
    if (analysis.fiberGrams < 6) suggestions.add(l10n.suggestMoreFiber);
    if (analysis.sodiumMilligrams > 700 || analysis.warnings.isNotEmpty) {
      suggestions.add(l10n.suggestLessSodium);
    }
    if (analysis.proteinGrams < 20) suggestions.add(l10n.suggestMoreProtein);
    if (analysis.calories > 700) suggestions.add(l10n.suggestSmallerPortion);
    if (suggestions.isEmpty) suggestions.add(l10n.suggestBalancedMeal);
    return suggestions.take(3).toList(growable: false);
  }

  String _analysisErrorMessage(AppLocalizations l10n, Object? error) {
    if (error is! FoodAnalysisException) return l10n.analysisFailed;
    return switch (error.type) {
      FoodAnalysisErrorType.noFoodDetected => l10n.noFoodDetected,
      FoodAnalysisErrorType.invalidImage => l10n.invalidImage,
      FoodAnalysisErrorType.imageTooLarge => l10n.imageTooLarge,
      FoodAnalysisErrorType.unauthorized => l10n.authenticationRequired,
      FoodAnalysisErrorType.premiumRequired => l10n.premiumRequired,
      FoodAnalysisErrorType.rateLimited => l10n.rateLimited,
      FoodAnalysisErrorType.timeout => l10n.analysisTimeout,
      FoodAnalysisErrorType.network => l10n.networkError,
      FoodAnalysisErrorType.serviceUnavailable => l10n.serviceUnavailable,
      FoodAnalysisErrorType.unknown => l10n.analysisFailed,
    };
  }
}

class _LockedReportCard extends StatelessWidget {
  const _LockedReportCard({required this.onUpgrade});

  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.deepEmerald, AppColors.teal],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: AppColors.champagneLight.withValues(alpha: .4),
        ),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.lock_rounded,
            color: AppColors.champagneLight,
            size: 30,
          ),
          const SizedBox(height: 10),
          Text(
            l10n.premiumReport,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            l10n.healthierSuggestions,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, height: 1.35),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onUpgrade,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.champagneLight,
              foregroundColor: AppColors.deepEmerald,
            ),
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
            label: Text(l10n.upgradeToPremium),
          ),
        ],
      ),
    );
  }
}

class _PremiumReportCard extends StatelessWidget {
  const _PremiumReportCard({required this.analysis, required this.suggestions});

  final FoodAnalysis analysis;
  final List<String> suggestions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(28),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: AppColors.champagne.withValues(alpha: .42)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x18064E3B),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [AppColors.champagneLight, AppColors.champagne],
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.workspace_premium_rounded,
                    color: AppColors.deepEmerald,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    l10n.premiumReport,
                    style: const TextStyle(
                      color: AppColors.teal,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 390;
                final health = _HealthScoreRing(score: analysis.healthScore);
                final macros = _MacroDistributionRing(analysis: analysis);
                if (compact) {
                  return Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [health, macros],
                      ),
                      const SizedBox(height: 18),
                      _PortionPanel(analysis: analysis),
                    ],
                  );
                }
                return Row(
                  children: [
                    health,
                    const SizedBox(width: 18),
                    macros,
                    const SizedBox(width: 18),
                    Expanded(child: _PortionPanel(analysis: analysis)),
                  ],
                );
              },
            ),
            const SizedBox(height: 22),
            _ReportSection(
              icon: Icons.shield_outlined,
              title: l10n.ingredientRisks,
              children: analysis.warnings.isEmpty
                  ? [_ReportLine(text: l10n.noIngredientRisks, positive: true)]
                  : analysis.warnings
                        .take(3)
                        .map((warning) => _ReportLine(text: warning))
                        .toList(growable: false),
            ),
            const SizedBox(height: 16),
            _ReportSection(
              icon: Icons.eco_outlined,
              title: l10n.healthierSuggestions,
              children: suggestions
                  .map(
                    (suggestion) =>
                        _ReportLine(text: suggestion, positive: true),
                  )
                  .toList(growable: false),
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                'AI Food Analyzer',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HealthScoreRing extends StatelessWidget {
  const _HealthScoreRing({required this.score});

  final int score;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SizedBox.square(
      dimension: 94,
      child: CustomPaint(
        painter: _RingPainter(
          values: [
            score.clamp(0, 100).toDouble(),
            (100 - score).clamp(0, 100).toDouble(),
          ],
          colors: const [AppColors.emerald, Color(0xFFE9EFEA)],
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$score',
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                l10n.healthScoreLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MacroDistributionRing extends StatelessWidget {
  const _MacroDistributionRing({required this.analysis});

  final FoodAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SizedBox.square(
      dimension: 94,
      child: CustomPaint(
        painter: _RingPainter(
          values: [
            (analysis.proteinGrams * 4).toDouble(),
            (analysis.carbsGrams * 4).toDouble(),
            (analysis.fatGrams * 9).toDouble(),
          ],
          colors: const [
            AppColors.emerald,
            Color(0xFFE49B3F),
            Color(0xFFD46A7E),
          ],
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(17),
            child: Text(
              l10n.macroDistribution,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.values, required this.colors});

  final List<double> values;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final total = values.fold<double>(0, (sum, value) => sum + value);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    var start = -1.5708;
    for (var index = 0; index < values.length; index++) {
      final sweep = total == 0
          ? (6.283 / values.length)
          : (values[index] / total) * 6.283;
      paint.color = colors[index];
      canvas.drawArc(rect.deflate(6), start, sweep - .035, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.colors != colors;
}

class _PortionPanel extends StatelessWidget {
  const _PortionPanel({required this.analysis});

  final FoodAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final weight = analysis.servingWeightGrams > 0
        ? l10n.gramValue(analysis.servingWeightGrams)
        : analysis.servingDescription;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.paleChampagne.withValues(alpha: .48),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.portionEstimate,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          Text(
            weight,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            analysis.servingDescription,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _ReportSection extends StatelessWidget {
  const _ReportSection({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: AppColors.teal),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        ...children,
      ],
    );
  }
}

class _ReportLine extends StatelessWidget {
  const _ReportLine({required this.text, this.positive = false});

  final String text;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            positive ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
            color: positive ? AppColors.emerald : const Color(0xFFD18431),
            size: 17,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _SaveError extends StatelessWidget {
  const _SaveError({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.errorContainer,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: colors.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(color: colors.onErrorContainer),
              ),
            ),
            TextButton(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ),
      ),
    );
  }
}

class _MealImage extends StatelessWidget {
  const _MealImage({required this.imagePath});

  final String imagePath;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: AppColors.champagne.withValues(alpha: 0.34)),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.18),
            blurRadius: 32,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: AspectRatio(
        aspectRatio: 16 / 10,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(29),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Image.file(
                  File(imagePath),
                  fit: BoxFit.cover,
                  color: colors.scrim.withValues(alpha: 0.18),
                  colorBlendMode: BlendMode.darken,
                ),
              ),
              Image.file(
                File(imagePath),
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) {
                  return Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: colors.onSurfaceVariant,
                      size: 56,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FoodIdentityCard extends StatelessWidget {
  const _FoodIdentityCard({
    required this.name,
    required this.serving,
    required this.confidenceLabel,
    required this.confidenceValue,
  });

  final String name;
  final String serving;
  final String confidenceLabel;
  final String confidenceValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.softBorder),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.07),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final details = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.emeraldBright, AppColors.emerald],
                  ),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.restaurant_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                        height: 1.12,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      serving,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          if (constraints.maxWidth < 280) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                details,
                const SizedBox(height: 14),
                _ConfidenceBadge(
                  label: confidenceLabel,
                  value: confidenceValue,
                ),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: details),
              const SizedBox(width: 10),
              _ConfidenceBadge(label: confidenceLabel, value: confidenceValue),
            ],
          );
        },
      ),
    );
  }
}

class _ConfidenceBadge extends StatelessWidget {
  const _ConfidenceBadge({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: Theme.of(context).brightness == Brightness.light
          ? AppColors.paleChampagne
          : const Color(0xFF463B22),
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Column(
          children: [
            Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                color: Theme.of(context).brightness == Brightness.light
                    ? const Color(0xFF4A3815)
                    : const Color(0xFFF8E7B8),
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Theme.of(context).brightness == Brightness.light
                    ? const Color(0xFF6D5728)
                    : const Color(0xFFEAD59D),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CaloriesCard extends StatelessWidget {
  const _CaloriesCard({
    required this.label,
    required this.value,
    required this.estimate,
  });

  final String label;
  final String value;
  final String estimate;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.emeraldBright, AppColors.emerald, AppColors.teal],
          stops: [0, 0.52, 1],
        ),
        border: Border.all(color: const Color(0x55F2DCA8)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x3D08745B),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
          BoxShadow(
            color: Color(0x22F2DCA8),
            blurRadius: 2,
            offset: Offset(0, -1),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -42,
            top: -54,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.09),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.local_fire_department_rounded,
                    color: AppColors.champagneLight,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label.toUpperCase(),
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        estimate,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xE6FFFFFF),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 27,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.9,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CorrectionSheet extends StatefulWidget {
  const _CorrectionSheet({
    required this.initialIngredients,
    required this.initialServing,
  });

  final String initialIngredients;
  final String initialServing;

  @override
  State<_CorrectionSheet> createState() => _CorrectionSheetState();
}

class _CorrectionSheetState extends State<_CorrectionSheet> {
  late final TextEditingController _ingredientsController;
  late final TextEditingController _servingController;

  @override
  void initState() {
    super.initState();
    _ingredientsController = TextEditingController(
      text: widget.initialIngredients,
    );
    _servingController = TextEditingController(text: widget.initialServing);
  }

  @override
  void dispose() {
    _ingredientsController.dispose();
    _servingController.dispose();
    super.dispose();
  }

  void _submit() {
    final ingredients = _ingredientsController.text.trim();
    final serving = _servingController.text.trim();
    if (ingredients.isEmpty || serving.isEmpty) return;
    Navigator.of(context).pop(
      FoodAnalysisCorrection(
        ingredients: ingredients,
        servingDescription: serving,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.correctionSheetTitle,
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(l10n.correctionSheetDescription),
          const SizedBox(height: 20),
          TextField(
            controller: _ingredientsController,
            maxLength: 300,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: l10n.mainIngredientsLabel,
              hintText: l10n.mainIngredientsHint,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _servingController,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: l10n.servingCorrectionLabel,
              hintText: l10n.servingCorrectionHint,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.reanalysisCostNotice,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _submit,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: Text(l10n.recalculateAnalysis),
          ),
        ],
      ),
    );
  }
}

class _NutrientCard extends StatelessWidget {
  const _NutrientCard({
    required this.width,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  final double width;
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SizedBox(
      width: width,
      child: Material(
        color: colors.surface.withValues(alpha: 0.9),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Column(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: color.withValues(alpha: 0.2)),
                ),
                child: Icon(icon, color: color, size: 19),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  maxLines: 1,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnalysisHighlights extends StatelessWidget {
  const _AnalysisHighlights({
    required this.healthLabel,
    required this.healthValue,
    required this.weightLabel,
    required this.weightValue,
  });

  final String healthLabel;
  final String healthValue;
  final String weightLabel;
  final String weightValue;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.primaryContainer.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Expanded(
              child: _HighlightItem(label: healthLabel, value: healthValue),
            ),
            SizedBox(
              height: 42,
              child: VerticalDivider(color: colors.outlineVariant),
            ),
            Expanded(
              child: _HighlightItem(label: weightLabel, value: weightValue),
            ),
          ],
        ),
      ),
    );
  }
}

class _HighlightItem extends StatelessWidget {
  const _HighlightItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _DetectedFoodsCard extends StatelessWidget {
  const _DetectedFoodsCard({required this.title, required this.foods});

  final String title;
  final List<DetectedFood> foods;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surface.withValues(alpha: 0.9),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(Icons.ramen_dining_rounded, color: AppColors.teal),
        title: Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: Text(
          foods.map((food) => food.name).take(2).join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        children: [
          for (var index = 0; index < foods.length; index++) ...[
            if (index > 0) const Divider(height: 20),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                foods[index].name,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.foodComponentSummary(
                  foods[index].estimatedWeightGrams,
                  foods[index].calories,
                  foods[index].confidencePercent,
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WarningsCard extends StatelessWidget {
  const _WarningsCard({required this.title, required this.warnings});

  final String title;
  final List<String> warnings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.tertiaryContainer.withValues(alpha: 0.48),
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: Icon(
          Icons.info_outline_rounded,
          color: colors.onTertiaryContainer,
        ),
        title: Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            color: colors.onTertiaryContainer,
            fontWeight: FontWeight.w800,
          ),
        ),
        subtitle: Text(
          '${warnings.length}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onTertiaryContainer,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        children: [
          for (final warning in warnings)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.circle,
                    size: 7,
                    color: colors.onTertiaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      warning,
                      style: TextStyle(
                        color: colors.onTertiaryContainer,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DescriptionCard extends StatelessWidget {
  const _DescriptionCard({required this.description});

  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Material(
      color: colors.secondaryContainer.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Text(
          description,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSecondaryContainer,
            height: 1.55,
          ),
        ),
      ),
    );
  }
}
