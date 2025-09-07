import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'achievment.dart';
import 'package:google_fonts/google_fonts.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> with SingleTickerProviderStateMixin {
  int _selectedTab = 0; // 0: Daily, 1: Weekly, 2: Monthly
  final DateFormat _dateFormat = DateFormat('yyyy-MM-dd 00:00:00.000');
  final DateFormat _monthFormat = DateFormat('yyyy-MM');
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  String _currentLanguage = 'english'; // Default language

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _fadeAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeIn),
    );
    _animationController.forward();
    
    // Get user language preference
    _getUserLanguage();
    
    // Check and award winners when screen loads (for demo purposes)
    // In production, this should be handled by a cloud function
    _checkAndAwardWinners();
  }

  Future<void> _getUserLanguage() async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      final userDoc = await _firestore.collection('users').doc(currentUser.uid).get();
      if (userDoc.exists) {
        final userData = userDoc.data() as Map<String, dynamic>;
        setState(() {
          _currentLanguage = userData['lang'] ?? 'english';
        });
      }
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  Future<void> _checkAndAwardWinners() async {
    final now = DateTime.now();
    final currentHour = now.hour;
    final currentMinute = now.minute;
    final currentWeekday = now.weekday;

    // Check if it's 11:59 PM (for demo, you can change the time)
    if (currentHour == 23 && currentMinute == 59) {
      // Award daily winners
      await _awardDailyWinners();
      
      // Check if it's Thursday (weekend starts from Friday)
      if (currentWeekday == DateTime.thursday) {
        await _awardWeeklyWinners();
      }
    }
  }

  Future<void> _awardDailyWinners() async {
    final todayKey = _dateFormat.format(DateTime.now());
    final users = await _firestore.collection('users').get();
    final usersWithScores = await _getUsersWithScores(users.docs, todayKey, 'daily');
    
    // Take top 3 users
    final top3 = usersWithScores.take(3).toList();
    
    // Award points for next day
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final tomorrowKey = _dateFormat.format(tomorrow);
    
    final batch = _firestore.batch();
    
    for (int i = 0; i < top3.length; i++) {
      final user = top3[i];
      final points = [20, 10, 5][i]; // 20 for 1st, 10 for 2nd, 5 for 3rd
      
      final userRef = _firestore.collection('users').doc(user['id']);
      final scoreRef = userRef.collection('score').doc(tomorrowKey);
      
      batch.set(scoreRef, {
        'score': FieldValue.increment(points),
        'awarded': true,
        'awardType': 'daily',
        'position': i + 1,
        'date': tomorrowKey,
      }, SetOptions(merge: true));
      
      // Add to winner history
      final winnerRef = userRef.collection('winner_history').doc();
      batch.set(winnerRef, {
        'type': 'daily',
        'position': i + 1,
        'points': points,
        'date': tomorrowKey,
        'awardedAt': DateTime.now(),
      });
    }
    
    await batch.commit();
  }

  Future<void> _awardWeeklyWinners() async {
    final weekDates = _getCurrentWeekDates();
    final users = await _firestore.collection('users').get();
    final usersWithScores = await _getUsersWithWeeklyScores(users.docs, weekDates);
    
    // Take top 3 users
    final top3 = usersWithScores.take(3).toList();
    
    final batch = _firestore.batch();
    
    for (int i = 0; i < top3.length; i++) {
      final user = top3[i];
      final points = [30, 20, 10][i]; // 30 for 1st, 20 for 2nd, 10 for 3rd
      
      final userRef = _firestore.collection('users').doc(user['id']);
      
      // Update weekly winner count
      batch.update(userRef, {
        'weekly_wins': FieldValue.increment(1),
        'total_weekly_points': FieldValue.increment(points),
      });
      
      // Add to winner history
      final winnerRef = userRef.collection('winner_history').doc();
      batch.set(winnerRef, {
        'type': 'weekly',
        'position': i + 1,
        'points': points,
        'week_start': weekDates.first,
        'week_end': weekDates.last,
        'awardedAt': DateTime.now(),
      });
      
      // Add points to next week's first day (Friday)
      final nextFriday = _getNextFriday();
      final nextFridayKey = _dateFormat.format(nextFriday);
      final scoreRef = userRef.collection('score').doc(nextFridayKey);
      
      batch.set(scoreRef, {
        'score': FieldValue.increment(points),
        'awarded': true,
        'awardType': 'weekly',
        'position': i + 1,
        'date': nextFridayKey,
      }, SetOptions(merge: true));
    }
    
    await batch.commit();
  }

  DateTime _getNextFriday() {
    final now = DateTime.now();
    int daysToAdd = DateTime.friday - now.weekday;
    if (daysToAdd <= 0) {
      daysToAdd += 7;
    }
    return now.add(Duration(days: daysToAdd));
  }

  List<String> _splitName(String fullName) {
    final parts = fullName.split(' ');
    if (parts.length <= 1) return [fullName, ''];
    return [
      parts.take(parts.length ~/ 2).join(' '),
      parts.skip(parts.length ~/ 2).join(' ')
    ];
  }

  String _getCurrentDateKey() {
    return _dateFormat.format(DateTime.now());
  }

  List<String> _getCurrentWeekDates() {
    final now = DateTime.now();
    final currentWeekday = now.weekday;
    DateTime friday;

    if (currentWeekday >= DateTime.friday) {
      friday = now.subtract(Duration(days: currentWeekday - DateTime.friday));
    } else {
      friday = now.subtract(Duration(days: 7 + currentWeekday - DateTime.friday));
    }

    final dates = <String>[];
    for (int i = 0; i < 7; i++) {
      final date = friday.add(Duration(days: i));
      dates.add(_dateFormat.format(date));
    }

    return dates;
  }

  String _getCurrentMonthKey() {
    return _monthFormat.format(DateTime.now());
  }

  // Translation methods
  String _translate(String english, String arabic) {
    return _currentLanguage == 'arabic' ? arabic : english;
  }

  TextStyle _getTextStyle(double fontSize, FontWeight fontWeight, Color color) {
    if (_currentLanguage == 'arabic') {
      return GoogleFonts.tajawal(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
      );
    } else {
      return TextStyle(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = FirebaseAuth.instance.currentUser?.uid;

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: Text(_translate('Leaderboard', 'لوحة المتصدرين'),
            style: _getTextStyle(24, FontWeight.bold, Colors.black)),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline, size: 28),
            onPressed: () {
              _showLeaderboardHelp(context);
            },
          ),
        ],
      ),
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: Column(
          children: [
            // Tabs for Daily, Weekly, Monthly
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
              child: Row(
                children: [
                  _buildTabButton(_translate('Daily', 'يومي'), 0),
                  const SizedBox(width: 8),
                  _buildTabButton(_translate('Weekly', 'أسبوعي'), 1),
                  const SizedBox(width: 8),
                  _buildTabButton(_translate('Monthly', 'شهري'), 2),
                ],
              ),
            ),
            const SizedBox(height: 8),
            
            // Leaderboard Content
            Expanded(
              child: _buildLeaderboardContent(currentUserId),
            ),
          ],
        ),
      ),
    );
  }

  void _showLeaderboardHelp(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_translate('Leaderboard Info', 'معلومات المتصدرين'),
            style: _getTextStyle(16, FontWeight.bold, Colors.black)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_translate('• Daily: Resets at midnight', '• يومي: يتم إعادة الضبط عند منتصف الليل'),
                style: _getTextStyle(14, FontWeight.normal, Colors.black87)),
            const SizedBox(height: 8),
            Text(_translate('• Weekly: Friday to Friday', '• أسبوعي: من الجمعة إلى الجمعة'),
                style: _getTextStyle(14, FontWeight.normal, Colors.black87)),
            const SizedBox(height: 8),
            Text(_translate('• Monthly: 1st to last day of month', '• شهري: من أول إلى آخر يوم في الشهر'),
                style: _getTextStyle(14, FontWeight.normal, Colors.black87)),
            const SizedBox(height: 8),
            Text(_translate('Points are earned by completing tasks and challenges.', 'يتم كسب النقاط من خلال إكمال المهام والتحديات.'),
                style: _getTextStyle(14, FontWeight.normal, Colors.black87)),
            const SizedBox(height: 8),
            Text(_translate('Daily winners get bonus points for next day:', 'يحصل الفائزون اليوميون على نقاط مكافأة لليوم التالي:'),
                style: _getTextStyle(14, FontWeight.normal, Colors.black87)),
            Text(_translate('🥇 20 points, 🥈 10 points, 🥉 5 points', '🥇 20 نقطة، 🥈 10 نقاط، 🥉 5 نقاط'),
                style: _getTextStyle(14, FontWeight.normal, Colors.black87)),
            const SizedBox(height: 8),
            Text(_translate('Weekly winners get bonus points for next week:', 'يحصل الفائزون الأسبوعيون على نقاط مكافأة للأسبوع التالي:'),
                style: _getTextStyle(14, FontWeight.normal, Colors.black87)),
            Text(_translate('🥇 30 points, 🥈 20 points, 🥉 10 points', '🥇 30 نقطة، 🥈 20 نقطة، 🥉 10 نقاط'),
                style: _getTextStyle(14, FontWeight.normal, Colors.black87)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_translate('OK', 'موافق'),
                style: _getTextStyle(14, FontWeight.bold, const Color(0xFFF5B905))),
          ),
        ],
      ),
    );
  }

  Widget _buildTabButton(String title, int index) {
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedTab = index;
            _animationController.reset();
            _animationController.forward();
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            gradient: _selectedTab == index 
                ? const LinearGradient(
                    colors: [Color(0xFFF5B905), Color(0xFFFFD700)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: _selectedTab == index ? null : Colors.grey.withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
            boxShadow: _selectedTab == index
                ? [
                    BoxShadow(
                      color: const Color(0xFFF5B905).withOpacity(0.3),
                      spreadRadius: 1,
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    )
                  ]
                : null,
          ),
          child: Center(
            child: Text(
              title,
              style: _getTextStyle(14, FontWeight.bold, 
                  _selectedTab == index ? Colors.white : Colors.black),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLeaderboardContent(String? currentUserId) {
    switch (_selectedTab) {
      case 0: // Daily
        return _buildDailyLeaderboard(currentUserId);
      case 1: // Weekly
        return _buildWeeklyLeaderboard(currentUserId);
      case 2: // Monthly
        return _buildMonthlyLeaderboard(currentUserId);
      default:
        return _buildDailyLeaderboard(currentUserId);
    }
  }

  Widget _buildDailyLeaderboard(String? currentUserId) {
    final todayKey = _getCurrentDateKey();

    return FutureBuilder<QuerySnapshot>(
      future: _firestore.collection('users').get(),
      builder: (context, usersSnapshot) {
        if (!usersSnapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFF5B905))));
        }

        final users = usersSnapshot.data!.docs;
        
        return FutureBuilder<List<Map<String, dynamic>>>(
          future: _getUsersWithScores(users, todayKey, 'daily'),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFF5B905))));
            }

            return _buildLeaderboardUI(snapshot.data!, currentUserId, 'daily');
          },
        );
      },
    );
  }

  Widget _buildWeeklyLeaderboard(String? currentUserId) {
    final weekDates = _getCurrentWeekDates();

    return FutureBuilder<QuerySnapshot>(
      future: _firestore.collection('users').get(),
      builder: (context, usersSnapshot) {
        if (!usersSnapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFF5B905))));
        }

        final users = usersSnapshot.data!.docs;
        
        return FutureBuilder<List<Map<String, dynamic>>>(
          future: _getUsersWithWeeklyScores(users, weekDates),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFF5B905))));
            }

            return _buildLeaderboardUI(snapshot.data!, currentUserId, 'weekly');
          },
        );
      },
    );
  }

  Widget _buildMonthlyLeaderboard(String? currentUserId) {
    final monthKey = _getCurrentMonthKey();

    return FutureBuilder<QuerySnapshot>(
      future: _firestore.collection('users').get(),
      builder: (context, usersSnapshot) {
        if (!usersSnapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFF5B905))));
        }

        final users = usersSnapshot.data!.docs;
        
        return FutureBuilder<List<Map<String, dynamic>>>(
          future: _getUsersWithMonthlyScores(users, monthKey),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(
                child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFF5B905))));
            }

            return _buildLeaderboardUI(snapshot.data!, currentUserId, 'monthly');
          },
        );
      },
    );
  }

  Future<List<Map<String, dynamic>>> _getUsersWithScores(
    List<QueryDocumentSnapshot> users, String dateKey, String scoreType) async {
    final List<Map<String, dynamic>> usersWithScores = [];
    final batch = _firestore.batch();

    // Prepare all the document references first
    final scoreRefs = users.map((user) => _firestore
        .collection('users')
        .doc(user.id)
        .collection('score')
        .doc(dateKey)).toList();

    // Get all documents in parallel
    final scores = await Future.wait(scoreRefs.map((ref) => ref.get()));

    for (int i = 0; i < users.length; i++) {
      final user = users[i];
      final scoreDoc = scores[i];
      final userData = user.data() as Map<String, dynamic>;
      final name = userData['name'] ?? 'Unknown';
      
      int score = 0;
      if (scoreDoc.exists) {
        final dynamic scoreData = scoreDoc.data()?['score'];
        score = (scoreData is num ? scoreData.toInt() : 0);
      }

      usersWithScores.add({
        'id': user.id,
        'name': name,
        '${scoreType}Score': score,
      });
    }

    usersWithScores.sort((a, b) {
      if (a['${scoreType}Score'] != b['${scoreType}Score']) {
        return b['${scoreType}Score'].compareTo(a['${scoreType}Score']);
      }
      return a['name'].compareTo(b['name']);
    });

    return usersWithScores;
  }

  Future<List<Map<String, dynamic>>> _getUsersWithWeeklyScores(
      List<QueryDocumentSnapshot> users, List<String> weekDates) async {
    final List<Map<String, dynamic>> usersWithScores = [];

    // Get all scores for all users in parallel
    final userScores = await Future.wait(users.map((user) async {
      final scoresSnapshot = await _firestore
          .collection('users')
          .doc(user.id)
          .collection('score')
          .where(FieldPath.documentId, whereIn: weekDates)
          .get();

      int weeklyScore = 0;
      for (final doc in scoresSnapshot.docs) {
        final dynamic scoreData = doc.data()['score'];
        weeklyScore += (scoreData is num ? scoreData.toInt() : 0);
      }

      final userData = user.data() as Map<String, dynamic>;
      return {
        'id': user.id,
        'name': userData['name'] ?? 'Unknown',
        'weeklyScore': weeklyScore,
      };
    }));

    userScores.sort((a, b) {
      if (a['weeklyScore'] != b['weeklyScore']) {
        return b['weeklyScore'].compareTo(a['weeklyScore']);
      }
      return a['name'].compareTo(b['name']);
    });

    return userScores;
  }

  Future<List<Map<String, dynamic>>> _getUsersWithMonthlyScores(
      List<QueryDocumentSnapshot> users, String monthKey) async {
    final List<Map<String, dynamic>> usersWithScores = [];

    // Get all scores for all users in parallel
    final userScores = await Future.wait(users.map((user) async {
      final scoresSnapshot = await _firestore
          .collection('users')
          .doc(user.id)
          .collection('score')
          .where(FieldPath.documentId, isGreaterThanOrEqualTo: '$monthKey-01')
          .where(FieldPath.documentId, isLessThanOrEqualTo: '$monthKey-31')
          .get();

      int monthlyScore = 0;
      for (final doc in scoresSnapshot.docs) {
        final dynamic scoreData = doc.data()['score'];
        monthlyScore += (scoreData is num ? scoreData.toInt() : 0);
      }

      final userData = user.data() as Map<String, dynamic>;
      return {
        'id': user.id,
        'name': userData['name'] ?? 'Unknown',
        'monthlyScore': monthlyScore,
      };
    }));

    userScores.sort((a, b) {
      if (a['monthlyScore'] != b['monthlyScore']) {
        return b['monthlyScore'].compareTo(a['monthlyScore']);
      }
      return a['name'].compareTo(b['name']);
    });

    return userScores;
  }

  Widget _buildLeaderboardUI(
      List<Map<String, dynamic>> usersWithScores, String? currentUserId, String scoreType) {
    // Find current user
    Map<String, dynamic>? currentUser;
    int currentUserRank = 0;
    if (currentUserId != null) {
      for (int i = 0; i < usersWithScores.length; i++) {
        if (usersWithScores[i]['id'] == currentUserId) {
          currentUser = usersWithScores[i];
          currentUserRank = i + 1;
          break;
        }
      }
    }
    
    // Take top 50 users
    final top50Users = usersWithScores.take(50).toList();

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // Top 3 Users with Podium
            if (top50Users.length >= 3) _buildTopThree(top50Users, scoreType),
            const SizedBox(height: 20),
            
            // Current User Card
            if (currentUser != null)
              _buildCurrentUserCard(currentUser, currentUserRank, scoreType),
            const SizedBox(height: 20),
            
            // Leaderboard Title
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: Colors.grey.withOpacity(0.1),
                    spreadRadius: 1,
                    blurRadius: 5,
                    offset: const Offset(0, 2),
                  )
                ],
              ),
              child: Row(
                children: [
                  Text(_translate('Rank', 'الترتيب'),
                      style: _getTextStyle(14, FontWeight.bold, Colors.grey)),
                  const Spacer(),
                  Text(_translate('User', 'المستخدم'),
                      style: _getTextStyle(14, FontWeight.bold, Colors.grey)),
                  const Spacer(),
                  Text(_translate('Points', 'النقاط'),
                      style: _getTextStyle(14, FontWeight.bold, Colors.grey)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            
            // Leaderboard List
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(15),
                boxShadow: [
                  BoxShadow(
                    color: Colors.grey.withOpacity(0.1),
                    spreadRadius: 2,
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  )
                ],
              ),
              child: ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: top50Users.length >= 3 ? top50Users.length - 3 : 0,
                separatorBuilder: (context, index) => const Divider(
                  height: 1,
                  thickness: 0.5,
                  indent: 16,
                  endIndent: 16,
                ),
                itemBuilder: (context, index) {
                  final userData = top50Users[index + 3];
                  final name = userData['name'] ?? 'Unknown';
                  final score = userData['${scoreType}Score'] ?? 0;
                  final isCurrentUser = userData['id'] == currentUserId;

                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      gradient: isCurrentUser
                          ? const LinearGradient(
                              colors: [Color(0xFFF5B905), Color(0xFFFFD700)],
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            )
                          : null,
                      color: isCurrentUser ? null : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child : ListTile(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => AchievementScreen(
                              userId: userData['id'],
                              userName: userData['name'],
                            ),
                          ),
                        );
                      },
                      leading: Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isCurrentUser ? Colors.white : const Color(0xFFF5B905),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${index + 4}',
                          style: _getTextStyle(14, FontWeight.bold, 
                              isCurrentUser ? const Color(0xFFF5B905) : Colors.white),
                        ),
                      ),
                      title: Text(
                        name,
                        style: _getTextStyle(14, 
                            isCurrentUser ? FontWeight.bold : FontWeight.normal, 
                            isCurrentUser ? Colors.white : Colors.black),
                      ),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: isCurrentUser
                              ? Colors.white.withOpacity(0.9)
                              : const Color(0xFFF5B905).withOpacity(0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          score.toString(),
                          style: _getTextStyle(14, FontWeight.bold, 
                              isCurrentUser ? const Color(0xFFF5B905) : Colors.black),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrentUserCard(
      Map<String, dynamic> currentUser, int rank, String scoreType) {
    final fullName = currentUser['name'] ?? 'Unknown';
    final score = currentUser['${scoreType}Score'] ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF5B905), Color(0xFFFFD700)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.3),
            spreadRadius: 2,
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _translate('Your ${scoreType.capitalize()} Position', 'مركزك في المتصدرين ${_translate(scoreType.capitalize(), _getArabicScoreType(scoreType))}'),
            style: _getTextStyle(14, FontWeight.bold, Colors.black54),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Colors.black,
                  shape: BoxShape.circle,
                ),
                child: Text('#$rank',
                    style: _getTextStyle(14, FontWeight.bold, Colors.white)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fullName,
                        style: _getTextStyle(18, FontWeight.bold, Colors.black)),
                    const SizedBox(height: 4),
                    Text('$score ${_translate('points', 'نقطة')}',
                        style: _getTextStyle(14, FontWeight.bold, Colors.black87)),
                  ],
                ),
              ),
              const Icon(Icons.emoji_events,
                  color: Colors.black, size: 36),
            ],
          ),
        ],
      ),
    );
  }

  String _getArabicScoreType(String scoreType) {
    switch (scoreType) {
      case 'daily': return 'اليومي';
      case 'weekly': return 'الأسبوعي';
      case 'monthly': return 'الشهري';
      default: return scoreType;
    }
  }

  Widget _buildTopThree(List<Map<String, dynamic>> users, String scoreType) {
    var first = users[0];
    var second = users[1];
    var third = users[2];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.1),
            spreadRadius: 2,
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _buildPodiumUser(second, 2, 100.0),
              _buildPodiumUser(first, 1, 140.0),
              _buildPodiumUser(third, 3, 80.0),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildUserBadge(second, 2, scoreType),
              _buildUserBadge(first, 1, scoreType),
              _buildUserBadge(third, 3, scoreType),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPodiumUser(Map<String, dynamic> user, int rank, double height) {
    Color podiumColor;
    switch (rank) {
      case 1:
        podiumColor = const Color(0xFFFFD700); // Gold
        break;
      case 2:
        podiumColor = const Color(0xFFC0C0C0); // Silver
        break;
      case 3:
        podiumColor = const Color(0xFFCD7F32); // Bronze
        break;
      default:
        podiumColor = Colors.grey;
    }

    return Column(
      children: [
        Container(
          width: 60,
          height: height,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                podiumColor,
                podiumColor.withOpacity(0.8),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: podiumColor.withOpacity(0.3),
                spreadRadius: 1,
                blurRadius: 6,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Center(
            child: Text('$rank',
                style: _getTextStyle(24, FontWeight.bold, Colors.white)),
          ),
        ),
      ],
    );
  }

  Widget _buildUserBadge(Map<String, dynamic> user, int rank, String scoreType) {
    final fullName = user['name'] ?? 'Unknown';
    final nameParts = _splitName(fullName);
    final score = user['${scoreType}Score'] ?? 0;

    String crownAsset;
    Color badgeColor;
    switch (rank) {
      case 1:
        crownAsset = '👑';
        badgeColor = const Color(0xFFFFD700);
        break;
      case 2:
        crownAsset = '🥈';
        badgeColor = const Color(0xFFC0C0C0);
        break;
      case 3:
        crownAsset = '🥉';
        badgeColor = const Color(0xFFCD7F32);
        break;
      default:
        crownAsset = '';
        badgeColor = Colors.transparent;
    }

    return Column(
      children: [
        Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [
                badgeColor,
                badgeColor.withOpacity(0.7),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: badgeColor.withOpacity(0.3),
                spreadRadius: 1,
                blurRadius: 6,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Center(
            child: Text(crownAsset,
                style: const TextStyle(fontSize: 24)),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: 80,
          child: Column(
            children: [
              Text(nameParts[0],
                  style: _getTextStyle(12, FontWeight.bold, Colors.black),
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis),
              if (nameParts[1].isNotEmpty)
                Text(nameParts[1],
                    style: _getTextStyle(12, FontWeight.bold, Colors.black),
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5B905).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('$score',
                    style: _getTextStyle(12, FontWeight.bold, const Color(0xFFF5B905))),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

extension StringExtension on String {
  String capitalize() {
    return "${this[0].toUpperCase()}${this.substring(1)}";
  }
}