import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/build_stamp.dart';
import '../../../core/format/field_validators.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/theme/app_shadows.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/theme/design_rules.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/action_pill_row.dart';
import '../../../core/widgets/money_breakdown.dart';
import '../../../core/widgets/page_bar.dart';
import '../../../core/widgets/rating_stars.dart';
import '../../../core/widgets/sign_in_required.dart';
import '../../../core/widgets/state_views.dart';
import '../../kitchens/domain/entities/kitchen_models.dart';
import '../../kitchens/presentation/widgets/kitchen_widgets.dart';

/// Specimen values for the gallery. Deliberately plain: this page shows what a
/// component looks like, and a real kitchen's name here would be a fake row on a
/// page someone might mistake for data.
const Kitchen _specimenKitchen = Kitchen(
  id: 'specimen',
  name: 'اسم المطبخ',
  area: 'الحي',
  description: 'سطر تعريفي قصير يوضح المطبخ.',
  minOrder: 100,
  deliveryFee: 15,
  prepMinutes: 30,
);

const List<KitchenDish> _specimenDishes = <KitchenDish>[
  KitchenDish(
    id: 'specimen-1',
    kitchenId: 'specimen',
    name: 'اسم الطبق',
    description: 'وصف قصير للطبق',
    price: 120,
  ),
  KitchenDish(
    id: 'specimen-2',
    kitchenId: 'specimen',
    name: 'طبق غير متاح',
    price: 85,
    available: false,
  ),
];

/// The specimen's own field name, used by every phone state below so the
/// gallery does not grow a new literal for each one.
const String _phoneLabel = 'رقم الموبايل';

/// Every component the app has, in every state it can be in, on one page.
///
/// It exists so the system can be judged in one place instead of screen by
/// screen, and so the next screen has something to be built from. Everything
/// here is the real widget from the real code with real props - a gallery of
/// drawings would prove nothing. Nothing links to this route: it is reachable by
/// URL only, so it never appears in a customer's path.
class DesignSystemScreen extends ConsumerStatefulWidget {
  const DesignSystemScreen({super.key});

  static const String routeName = '/design-system';

  @override
  ConsumerState<DesignSystemScreen> createState() => _DesignSystemScreenState();
}

class _DesignSystemScreenState extends ConsumerState<DesignSystemScreen> {
  final GlobalKey<FormState> _errorForm = GlobalKey<FormState>();
  final TextEditingController _filled = TextEditingController(text: 'عمرو عبدو');
  int _chip = 1;

  @override
  void initState() {
    super.initState();
    // The error state has to be a real validation failure, not a red border
    // painted by hand: this is what a screen gets after a submit.
    WidgetsBinding.instance.addPostFrameCallback((_) => _errorForm.currentState?.validate());
  }

  @override
  void dispose() {
    _filled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const AppPageBar(title: 'نظام التصميم', showHome: false),
      body: ListView(
        padding: EdgeInsets.symmetric(
          horizontal: DesignRules.gutterFor(width),
          vertical: AppSpacing.s16,
        ),
        children: <Widget>[
          _Section(
            title: 'الألوان',
            note: 'كل لون من الـ tokens النشطة، لا من قيم مكتوبة هنا',
            children: <Widget>[
              Wrap(
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s8,
                children: <Widget>[
                  _Swatch('primary', AppColors.primary),
                  _Swatch('primaryDark', AppColors.primaryDark),
                  _Swatch('primarySoft', AppColors.primarySoft),
                  _Swatch('accent', AppColors.accent),
                  _Swatch('warning', AppColors.warning),
                  _Swatch('danger', AppColors.danger),
                  _Swatch('surface', AppColors.surface),
                  _Swatch('background', AppColors.background),
                  _Swatch('surfaceMuted', AppColors.surfaceMuted),
                  _Swatch('border', AppColors.border),
                  _Swatch('textPrimary', AppColors.textPrimary),
                  _Swatch('textSecondary', AppColors.textSecondary),
                ],
              ),
            ],
          ),
          _Section(
            title: 'المسافات',
            note: 'مقياس واحد: 2 · 4 · 6 · 8 · 10 · 12 · 16 · 20 · 24 · 32 · 48، '
                'وهامش الصفحة ${DesignRules.gutterFor(width).toInt()} عند عرض ${width.toInt()}',
            children: <Widget>[
              for (final double s in <double>[
                AppSpacing.s4,
                AppSpacing.s8,
                AppSpacing.s12,
                AppSpacing.s16,
                AppSpacing.s24,
                AppSpacing.s32,
                AppSpacing.s48,
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.s6),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 44,
                        child: Text('${s.toInt()}', style: DesignRules.captionStyle),
                      ),
                      Container(
                        height: 10,
                        width: s,
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: AppRadius.smAll,
                          border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          _Section(
            title: 'الحواف والظل',
            note: 'بطاقة ${AppRadius.md.toInt()} · حقل ${AppRadius.md.toInt()} · '
                'حبة pill · حوار ${AppRadius.xl.toInt()} · شيت من أعلى ${AppRadius.xxl.toInt()}',
            children: <Widget>[
              Wrap(
                spacing: AppSpacing.s12,
                runSpacing: AppSpacing.s12,
                children: <Widget>[
                  for (final MapEntry<String, BorderRadius> e in <String, BorderRadius>{
                    'sm 8': AppRadius.smAll,
                    'md 12': AppRadius.mdAll,
                    'lg 16': AppRadius.lgAll,
                    'xl 20': AppRadius.xlAll,
                    'pill': AppRadius.pillAll,
                  }.entries)
                    Container(
                      width: 74,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: e.value,
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(e.key, style: DesignRules.captionStyle),
                    ),
                ],
              ),
              AppSpacing.h16,
              Wrap(
                spacing: AppSpacing.s12,
                runSpacing: AppSpacing.s12,
                children: <Widget>[
                  for (final MapEntry<String, List<BoxShadow>> e in <String, List<BoxShadow>>{
                    'card': DesignRules.cardShadow,
                    'floating': DesignRules.floatingShadow,
                    'overlay': DesignRules.overlayShadow,
                  }.entries)
                    Container(
                      width: 96,
                      height: 64,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: DesignRules.cardRadius,
                        boxShadow: e.value,
                      ),
                      child: Text(e.key, style: DesignRules.captionStyle),
                    ),
                ],
              ),
            ],
          ),
          _Section(
            title: 'الخطوط',
            note: 'أصغر مقاس مسموح ${AppTextStyles.minSize.toInt()} — تحته تفقد الحروف العربية نقطها',
            children: <Widget>[
              Text('عنوان الشاشة · 20/700', style: DesignRules.titleStyle),
              AppSpacing.h8,
              Text('عنوان قسم · 16/700', style: DesignRules.sectionStyle),
              AppSpacing.h8,
              Text('نص عادي · 13/500', style: DesignRules.bodyStyle),
              AppSpacing.h8,
              Text('سطر ثانوي · 12/400', style: DesignRules.captionStyle),
              AppSpacing.h8,
              Text('1,500.50 ج.م', style: DesignRules.numberStyle),
            ],
          ),
          _Section(
            title: 'الأزرار',
            note: 'عائلة واحدة: AppButton بأربع نغمات، وكل حالة مرسومة بخصائصها',
            children: <Widget>[
              for (final AppButtonTone tone in AppButtonTone.values) ...<Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: AppButton(
                        label: '${tone.name} · مفعّل',
                        icon: Icons.check_rounded,
                        tone: tone,
                        onPressed: () {},
                      ),
                    ),
                    AppSpacing.w8,
                    Expanded(
                      child: AppButton(
                        label: '${tone.name} · معطّل',
                        tone: tone,
                        onPressed: null,
                      ),
                    ),
                  ],
                ),
                AppSpacing.h8,
              ],
              AppButton(
                label: 'جارٍ التنفيذ',
                loading: true,
                onPressed: () {},
              ),
              AppSpacing.h12,
              Text('الإجراء الهادئ: 85 TextButton بلا token وراءها، وهذا هو واحدها',
                  style: DesignRules.captionStyle),
              AppSpacing.h8,
              Wrap(
                spacing: AppSpacing.s8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  TextButton(
                    style: DesignRules.quietAction,
                    onPressed: () {},
                    child: const Text('تعديل'),
                  ),
                  TextButton(
                    style: DesignRules.quietAction,
                    onPressed: null,
                    child: const Text('معطّل'),
                  ),
                  TextButton(
                    style: DesignRules.quietAction,
                    onPressed: () {},
                    child: const Text('عرض الكل'),
                  ),
                ],
              ),
              AppSpacing.h12,
              Text('صف إجراءات: يتكدّس بدل أن يقصّ', style: DesignRules.captionStyle),
              AppSpacing.h8,
              ActionPillRow(
                actions: <PillAction>[
                  PillAction(label: 'رفض', icon: Icons.close_rounded, onPressed: () {}),
                  PillAction(label: 'قبول', icon: Icons.check_rounded, onPressed: () {}, primary: true),
                ],
              ),
            ],
          ),
          _Section(
            title: 'الحقول',
            note: 'فارغ · مملوء · خطأ حقيقي من validator · خطأ من الحقل · صحيح بعد أول كتابة · معطّل',
            children: <Widget>[
              AppTextField(
                label: 'الاسم',
                hint: 'اكتب اسمك',
                prefixIcon: Icons.person_outline,
              ),
              AppSpacing.h12,
              AppTextField(
                label: _phoneLabel,
                controller: _filled,
                prefixIcon: Icons.phone_iphone_rounded,
                helperText: '11 رقمًا تبدأ بـ 01',
              ),
              AppSpacing.h12,
              Form(
                key: _errorForm,
                child: AppTextField(
                  label: 'المدينة',
                  hint: 'مطلوب',
                  validator: (String? v) => (v == null || v.isEmpty) ? 'المدينة مطلوبة' : null,
                ),
              ),
              AppSpacing.h12,
              // The two states a reader can put a field into, and the sentence
              // that names the rule it broke.
              AppTextField(
                label: _phoneLabel,
                initialValue: '010ab',
                keyboardType: TextInputType.phone,
                error: FieldValidators.phone('010ab'),
                reserveMessageSpace: true,
                showSuccessState: true,
              ),
              AppSpacing.h12,
              AppTextField(
                label: _phoneLabel,
                initialValue: '01012345678',
                keyboardType: TextInputType.phone,
                error: FieldValidators.phone('01012345678'),
                reserveMessageSpace: true,
                showSuccessState: true,
              ),
              AppSpacing.h12,
              const AppTextField(
                label: 'معطّل',
                initialValue: 'لا يمكن تعديله',
                enabled: false,
              ),
            ],
          ),
          _Section(
            title: 'الشرائح',
            note: 'شريحة واحدة للفلترة، وحالتها المختارة من لون واحد',
            children: <Widget>[
              Wrap(
                spacing: AppSpacing.s8,
                children: <Widget>[
                  for (int i = 0; i < 4; i++)
                    ChoiceChip(
                      label: Text(<String>['الكل', 'إيداع', 'سحب', 'أرباح'][i]),
                      selected: _chip == i,
                      onSelected: (_) => setState(() => _chip = i),
                    ),
                ],
              ),
            ],
          ),
          _Section(
            title: 'البطاقات والصفوف',
            note: 'بطاقة على الأرضية بظل واحد، وصفوف بسماكة واحدة',
            children: <Widget>[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const SectionHeader(title: 'عنوان البطاقة', subtitle: 'وسطر يوضحها'),
                    AppSpacing.h12,
                    const InfoRow(label: 'الإجمالي', value: '1,500.50 ج.م'),
                    const Divider(height: 1),
                    const InfoRow(label: 'الحالة', value: 'قيد المراجعة'),
                  ],
                ),
              ),
              AppSpacing.h12,
              Wrap(
                spacing: AppSpacing.s8,
                runSpacing: AppSpacing.s8,
                children: <Widget>[
                  StatusBadge(label: 'جديد', color: AppColors.primary),
                  StatusBadge(label: 'مقبول', color: AppColors.accent, filled: true),
                  StatusBadge(label: 'مرفوض', color: AppColors.danger),
                  StatusBadge(label: 'قيد المراجعة', color: AppColors.warning),
                ],
              ),
              AppSpacing.h12,
              const RatingStars(rating: 4.5, showLabel: true),
              AppSpacing.h8,
              const RatingStars(rating: 0),
            ],
          ),
          _Section(
            title: 'الحالات',
            note: 'عائلة واحدة: EmptyState / ErrorState / LoadingSkeleton',
            children: <Widget>[
              const EmptyState(
                title: 'لا توجد طلبات',
                message: 'طلباتك الجديدة ستظهر هنا.',
                icon: Icons.receipt_long_outlined,
              ),
              AppSpacing.h16,
              const ErrorState(message: 'تعذّر تحميل البيانات. جرّب تاني.', onRetry: null),
              AppSpacing.h16,
              const LoadingSkeleton(itemCount: 2, height: 56),
              AppSpacing.h16,
              SignInRequired(title: 'لازم تسجّل دخولك'),
            ],
          ),
          _Section(
            title: 'بطاقات المطبخ',
            note: 'المكوّنات الحقيقية من kitchen_widgets.dart بلا provider ولا راوتر. '
                'القيم هنا عيّنات للعرض فقط، وليست بيانات مطبخ حقيقية',
            children: <Widget>[
              KitchenCard(
                kitchen: _specimenKitchen,
                onTap: () {},
                dishes: _specimenDishes,
              ),
              AppSpacing.h16,
              for (final KitchenDish dish in _specimenDishes) ...<Widget>[
                DishTile(
                  dish: dish,
                  qty: 0,
                  onAdd: () {},
                ),
                AppSpacing.h8,
                DishTile(
                  dish: dish,
                  qty: 2,
                  onAdd: () {},
                  onIncrement: () {},
                  onDecrement: () {},
                ),
                AppSpacing.h16,
              ],
            ],
          ),
          _Section(
            title: 'كتلة المبلغ',
            note: 'صفوف بفواصل تبان · عمود المبالغ بنفس العرض وعلامة الفاصلة تحت بعض · '
                'وصف الإجمالي على درجة لون مختلفة وفوقه خط أتقل',
            children: <Widget>[
              MoneyBreakdown(
                lines: const <MoneyLine>[
                  MoneyLine('إجمالي الأكل', 150),
                  MoneyLine('التوصيل', 15),
                  MoneyLine('رسوم الخدمة', 3, note: 'ثابتة على كل طلب'),
                ],
                total: 168,
                totalLabel: 'الإجمالي',
                footnote: 'يُدفع كاش عند التسليم.',
              ),
              AppSpacing.h16,
              MoneyBreakdown(
                compact: true,
                lines: const <MoneyLine>[
                  MoneyLine('إجمالي الأكل', 1500),
                  MoneyLine('التوصيل', 15),
                ],
                total: 1515,
                totalLabel: 'الإجمالي',
              ),
            ],
          ),
          _Section(
            title: 'نهاية القائمة',
            note: 'زر لا رابط · صف تحميل بشكل الصف الذي يحل مكانه · '
                'ونص النهاية لا يظهر أثناء التحميل',
            children: <Widget>[
              const LoadingSkeleton(itemCount: 1, height: 56),
              AppSpacing.h12,
              AppButton(
                label: 'تحميل المزيد',
                icon: Icons.expand_more_rounded,
                tone: AppButtonTone.neutral,
                onPressed: () {},
              ),
              AppSpacing.h12,
              Center(
                child: Text('لا يوجد المزيد', style: DesignRules.captionStyle),
              ),
            ],
          ),
          _Section(
            title: 'نسخة البناء',
            note: 'لم تعد على شاشة العميل: كانت مفيدة وقت مطاردة أي نسخة تعمل، '
                'وهي الآن مجرد نص في وجهه',
            children: <Widget>[
              Text('build $kBuildStamp',
                  key: const ValueKey<String>('build-stamp'),
                  style: DesignRules.captionStyle),
            ],
          ),
          _Section(
            title: 'شريط الصفحة',
            note: 'السطح فوق الأرضية، وخط فاصل تحته، وسهم رجوع حين يوجد ما يعود',
            children: <Widget>[
              ClipRRect(
                borderRadius: AppRadius.lgAll,
                child: SizedBox(
                  height: 56,
                  child: AppPageBar(title: 'شاشة مدفوعة', showHome: false),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.note});

  final String title;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: DesignRules.sectionStyle),
          if (note != null) ...<Widget>[
            AppSpacing.h4,
            Text(note!, style: DesignRules.captionStyle),
          ],
          AppSpacing.h12,
          ...children,
        ],
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.name, this.color);

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 84,
          height: 44,
          decoration: BoxDecoration(
            color: color,
            borderRadius: AppRadius.smAll,
            border: Border.all(color: AppColors.border),
          ),
        ),
        AppSpacing.h4,
        Text(name, style: DesignRules.captionStyle),
      ],
    );
  }
}
