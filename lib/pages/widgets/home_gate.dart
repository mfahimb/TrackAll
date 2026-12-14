import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../home_page.dart' as home;
import '../technician_task_page.dart';
import 'package:trackall_app/services/downtime/technician_task_service.dart';

/// Decides which landing page to show after login/company selection.
class HomeGate extends StatelessWidget {
  const HomeGate({super.key});

  Future<bool> _isTech() async {
    final prefs = await SharedPreferences.getInstance();
    return await TechnicianTaskService.isTechnician(prefs.getString('userId'));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isTech(),
      builder: (_, s) {
        if (!s.hasData) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        return s.data! ? const TechnicianTaskPage() : const home.HomePage();
      },
    );
  }
}