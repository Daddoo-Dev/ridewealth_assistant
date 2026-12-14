import 'package:flutter/material.dart';
import '../theme/app_themes.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';
import 'dart:convert';
import '../services/log_reminder_service.dart';
import '../services/mileage_entry_service.dart';
import '../services/pending_entry_queue.dart';
import '../services/trial_prompt_service.dart';
import '../services/user_settings.dart';
import '../widgets/trial_start_dialog.dart';

class MileageScreen extends StatefulWidget {
  @override
  MileageScreenState createState() => MileageScreenState();
}

class MileageScreenState extends State<MileageScreen> {
  final supabase = Supabase.instance.client;

  List<Map<String, dynamic>> mileages = [];
  TextEditingController startMileageController = TextEditingController();
  TextEditingController endMileageController = TextEditingController();
  TextEditingController notesController = TextEditingController();
  DateTime selectedDate = DateTime.now();
  String error = "";
  String distanceUnit = 'km';
  bool showTransactions = false;
  Map<String, dynamic>? editingMileage;

  @override
  void initState() {
    super.initState();
    loadMileages();
    loadStoredStartMileage();
    UserSettings.load().then((settings) {
      if (mounted) setState(() => distanceUnit = settings.distanceUnit);
    });
  }

  Future<void> loadMileages() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    try {
      final response = await supabase
          .from('mileage')
          .select()
          .eq('user_id', user.id)
          .order('start_date', ascending: false);
      
      final remote = (response as List)
          .map((doc) => Map<String, dynamic>.from(doc as Map))
          .toList();
      final merged = await PendingEntryQueue.merge('mileage', remote);
      if (!mounted) return;
      setState(() {
        mileages = merged;
      });
    } catch (e) {
      debugPrint("Error loading mileages: $e");
      final merged = await PendingEntryQueue.merge('mileage', mileages);
      if (!mounted) return;
      setState(() {
        mileages = merged;
        error = merged.isEmpty
            ? "Failed to load mileages. Please try again."
            : "Couldn't refresh mileage. Entries saved on this phone are still listed.";
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Failed to load mileages. Please try again.")),
      );
    }
  }

  Future<void> loadStoredStartMileage() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    String? storedStartMileage = prefs.getString('startMileage');
    if (storedStartMileage != null) {
      Map<String, dynamic> startMileageData = jsonDecode(storedStartMileage);
      setState(() {
        startMileageController.text = startMileageData['mileage'].toString();
        selectedDate = DateTime.parse(startMileageData['date']);
      });
    }
  }

  Future<void> completeMileage() async {
    if (startMileageController.text.isEmpty || endMileageController.text.isEmpty) {
      setState(() {
        error = "Both start and end mileage must be entered to submit.";
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Both start and end mileage must be entered to submit.")),
      );
      return;
    }

    int startMileage;
    int endMileage;

    try {
      startMileage = int.parse(startMileageController.text);
      endMileage = int.parse(endMileageController.text);
    } catch (e) {
      setState(() {
        error = "Mileage must be valid numbers.";
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Mileage must be valid numbers.")),
      );
      return;
    }

    final result = await MileageEntryService.submit(
      startMileage: startMileage,
      endMileage: endMileage,
      date: selectedDate,
      notes: notesController.text,
    );

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        startMileageController.clear();
        endMileageController.clear();
        notesController.clear();
        selectedDate = DateTime.now();
        error = '';
      });
      await loadMileages();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.queued
              ? pendingSyncMessage
              : "Mileage submitted successfully"),
        ),
      );
      await _afterMileageSaved(result.totalMiles ?? 0);
    } else {
      setState(() {
        error = result.error!;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error!)),
      );
    }
  }

  Future<void> _afterMileageSaved(int miles) async {
    if (await TrialPromptService.shouldShow()) {
      await TrialPromptService.markShown();
      if (!mounted) return;
      final copy = await TrialPromptService.copyForTrip(miles);
      if (!mounted) return;
      await showTrialStartDialog(context, copy: copy);
    }
    await LogReminderService.requestAndSchedule();
  }

  Future<void> saveStartMileage() async {
    if (startMileageController.text.isEmpty) {
      setState(() {
        error = "Please enter your start mileage to save.";
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Please enter your start mileage to save.")),
      );
      return;
    }
    SharedPreferences prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> startMileageData = {
      'mileage': int.parse(startMileageController.text),
      'date': selectedDate.toIso8601String(),
    };
    await prefs.setString('startMileage', jsonEncode(startMileageData));
    setState(() {
      error = '';
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("Start Mileage Saved")),
    );
  }

  void editMileage(Map<String, dynamic> mileage) {
    setState(() {
      editingMileage = mileage;
      startMileageController.text = mileage['start_mileage'].toString();
      endMileageController.text = mileage['end_mileage'].toString();
      selectedDate = DateTime.parse(mileage['start_date']);
    });
  }

  Future<void> deleteMileage(String id) async {
    bool confirm = await showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Confirm Delete'),
            content:
                Text('Are you sure you want to delete this mileage entry?'),
            actions: [
              TextButton(
                child: Text('Cancel'),
                onPressed: () => Navigator.of(context).pop(false),
              ),
              TextButton(
                child: Text('Delete'),
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ) ??
        false;

    if (confirm) {
      if (await PendingEntryQueue.deleteIfQueued(id)) {
        if (!mounted) return;
        await loadMileages();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Mileage deleted successfully")),
        );
        return;
      }
      try {
        await supabase.from('mileage').delete().eq('id', id);
        if (!mounted) return;
        await loadMileages();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Mileage deleted successfully")),
        );
      } catch (e) {
        debugPrint("Error deleting mileage: $e");
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Failed to delete mileage. Please try again.")),
        );
      }
    }
  }

  void cancelEdit() {
    setState(() {
      editingMileage = null;
      startMileageController.clear();
      endMileageController.clear();
      selectedDate = DateTime.now();
    });
  }

  String formatDate(dynamic date) {
    if (date is DateTime) {
      return DateFormat('MM/dd/yyyy').format(date.toLocal());
    } else if (date is String) {
      return DateFormat('MM/dd/yyyy').format(DateTime.parse(date).toLocal());
    }
    return 'Invalid Date';
  }

  DateTime parseDate(dynamic date) {
    if (date is DateTime) {
      return date.toLocal();
    } else if (date is String) {
      return DateTime.parse(date).toLocal();
    }
    return DateTime.now(); // Default to current date if parsing fails
  }

  Map<int, Map<String, List<Map<String, dynamic>>>>
      groupMileagesByYearAndMonth() {
    Map<int, Map<String, List<Map<String, dynamic>>>> grouped = {};
    for (var mileage in mileages) {
      DateTime date = DateTime.parse(mileage['start_date']);
      int year = date.year;
      String month = DateFormat('MMMM').format(date);
      grouped.putIfAbsent(year, () => {});
      grouped[year]!.putIfAbsent(month, () => []);
      grouped[year]![month]!.add(mileage);
    }
    return grouped;
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                editingMileage != null ? 'Edit Mileage' : 'Add Mileage',
                style: AppThemes.titleLarge,
              ),
              if (editingMileage == null && mileages.isEmpty) ...[
                SizedBox(height: 12),
                Text(
                  'Log today\'s start and end mileage. That is the deduction you keep at tax time.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ],
              SizedBox(height: 16),
              TextField(
                controller: startMileageController,
                decoration: AppThemes.getInputDecoration(context)
                    .copyWith(labelText: 'Start Mileage'),
                keyboardType: TextInputType.number,
              ),
              SizedBox(height: 8),
              ElevatedButton(
                onPressed: saveStartMileage,
                style: AppThemes.elevatedButtonStyle,
                child: Text('Save Mileage'),
              ),
              SizedBox(height: 8),
              TextField(
                controller: endMileageController,
                decoration: AppThemes.getInputDecoration(context)
                    .copyWith(labelText: 'End Mileage'),
                keyboardType: TextInputType.number,
              ),
              SizedBox(height: 8),
              TextField(
                controller: notesController,
                decoration: AppThemes.getInputDecoration(context)
                    .copyWith(
                      labelText: 'Notes (Optional)',
                      hintText: 'Add notes about this trip',
                    ),
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
              ),
              SizedBox(height: 16),
              ElevatedButton(
                onPressed: completeMileage,
                style: AppThemes.elevatedButtonStyle,
                child: Text('Submit Mileage'),
              ),
              SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Date: ${DateFormat('yyyy-MM-dd').format(selectedDate)}',
                    style: AppThemes.bodyLarge,
                  ),
                  ElevatedButton(
                    onPressed: () async {
                      final DateTime? picked = await showDatePicker(
                        context: context,
                        initialDate: selectedDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now().add(const Duration(days: 1)),
                      );
                      if (picked != null && picked != selectedDate) {
                        setState(() {
                          selectedDate = picked;
                        });
                      }
                    },
                    style: AppThemes.elevatedButtonStyle,
                    child: Text('Select date'),
                  ),
                ],
              ),
              SizedBox(height: 16),
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                  child: Text(error, style: AppThemes.errorText),
                ),
              SwitchListTile(
                title: Text('Show Mileage Entries', style: AppThemes.bodyLarge),
                value: showTransactions,
                onChanged: (bool value) {
                  setState(() {
                    showTransactions = value;
                  });
                },
                activeColor: AppThemes.primaryColor,
              ),
              if (showTransactions) ...[
                Text('Mileage List', style: AppThemes.titleMedium),
                ...groupMileagesByYearAndMonth().entries.map((yearEntry) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(yearEntry.key.toString(),
                          style: AppThemes.titleSmall),
                      ...yearEntry.value.entries.map((monthEntry) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(monthEntry.key, style: AppThemes.bodyLarge),
                            ...monthEntry.value.map((mileage) {
                              return Card(
                                child: ListTile(
                                  title: Text(
                                    'Date: ${formatDate(mileage['start_date'])}',
                                    style: AppThemes.listTileTitle,
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Start: ${mileage['start_mileage']} $distanceUnit',
                                        style: AppThemes.bodyMedium,
                                      ),
                                      Text(
                                        'End: ${mileage['end_mileage']} $distanceUnit',
                                        style: AppThemes.bodyMedium,
                                      ),
                                      Text(
                                        'Total: ${mileage['end_mileage'] - mileage['start_mileage']} $distanceUnit',
                                        style: AppThemes.listTileAmount,
                                      ),
                                      if (mileage['pending_sync'] == true)
                                        Text(
                                          'Waiting to sync',
                                          style: AppThemes.bodyMedium,
                                        ),
                                    ],
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: Icon(Icons.edit,
                                            color: AppThemes.primaryColor),
                                        onPressed: () => editMileage(mileage),
                                      ),
                                      IconButton(
                                        icon: Icon(Icons.delete,
                                            color: AppThemes.errorColor),
                                        onPressed: () =>
                                            deleteMileage(mileage['id']),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ],
                        );
                      }),
                    ],
                  );
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
