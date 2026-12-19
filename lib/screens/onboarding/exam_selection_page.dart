import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants.dart';
import '../../core/responsive.dart';
import '../../providers/question_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/exam_date_picker.dart';
import '../main_layout.dart';

class ExamSelectionPage extends StatelessWidget {
  const ExamSelectionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final exams = AppConstants.examSubjects.keys.toList();
    final colorScheme = Theme.of(context).colorScheme;
    final current = context.watch<QuestionProvider>().selectedExam;
    // Ayarlar'dan açıldıysa geri dönülebilir; ilk kurulumda seçim zorunlu
    final canGoBack = Navigator.canPop(context);

    return Scaffold(
      appBar: canGoBack ? AppBar(title: const Text('Hedef Sınav')) : null,
      body: SafeArea(
        // Başlık ve seçenekler birlikte kayar (yatay telefonda sabit başlık seçeneklere yer bırakmıyordu);
        // tablette ortada, okunaklı genişlikte
        child: LayoutBuilder(builder: (context, constraints) {
          final short = isShortHeight(constraints.biggest);
          final inset = centeredInsets(context, constraints.maxWidth, min: 24, maxWidth: 640);
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: inset.copyWith(top: short || canGoBack ? 16 : 72),
                sliver: SliverToBoxAdapter(
                  child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.school_outlined, size: short ? 40 : 64, color: Theme.of(context).colorScheme.primary),
              SizedBox(height: short ? 12 : 24),
              Text(
                "Hangi sınava\nhazırlanıyorsun?",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                "Ders listesi ve sınav geri sayımı seçtiğin sınava göre ayarlanır. Ayarlar'dan istediğin zaman değiştirebilirsin.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: short ? 24 : 40),
            ],
                  ),
                ),
              ),
              SliverPadding(
                padding: inset.copyWith(bottom: 24),
                // Sütun sayısı genişliğe göre: telefonda 2, daha genişte 3
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    childAspectRatio: 2.0,
                  ),
                  itemCount: exams.length,
                  itemBuilder: (context, index) {
                    final exam = exams[index];
                    final selected = exam == current;
                    return Semantics(
                      selected: selected,
                      button: true,
                      child: AppCard(
                        padding: EdgeInsets.zero,
                        color: selected ? colorScheme.primary : null,
                        onTap: () async {
                          final provider = context.read<QuestionProvider>();
                          await provider.saveUserExam(exam);
                          // "Diğer"in resmi tarihi yok: geri sayım için tarih sorulur (atlanabilir, Ayarlar'dan da seçilir)
                          if (exam == 'Diğer' && provider.customExamDate == null && context.mounted) {
                            await pickCustomExamDate(context, cancelText: 'Şimdi değil');
                          }
                          if (context.mounted) {
                            if (Navigator.canPop(context)) {
                              Navigator.pop(context); // Zaten uygulamanın içinden çağrıldıysa sadece kapat
                            } else {
                              final prefs = await SharedPreferences.getInstance();
                              await prefs.setBool('isFirstTime', false);
                              if (context.mounted) {
                                Navigator.pushReplacement(
                                  context,
                                  MaterialPageRoute(builder: (_) => const MainLayout()),
                                );
                              }
                            }
                          }
                        },
                        child: Center(
                          child: Text(
                            exam,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: selected ? colorScheme.onPrimary : colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}
