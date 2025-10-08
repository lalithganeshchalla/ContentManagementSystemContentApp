import 'package:content_app/splash/splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Load saved IP or use auto-detection
  final prefs = await SharedPreferences.getInstance();
  final savedIP = prefs.getString('server_ip');
  
  runApp(MyApp(initialIP: savedIP));
}

class MyApp extends StatelessWidget {
  final String? initialIP;
  
  MyApp({this.initialIP});
  
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Content Display App',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        // visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      home: SplashScreen(),
      //ContentScreen(initialIP: initialIP),
      debugShowCheckedModeBanner: false,
    );
  }
}

class ContentItem {
  final String id;
  final String title;
  final String description;
  final String imageUrl;
  final DateTime createdAt;

  ContentItem({
    required this.id,
    required this.title,
    required this.description,
    required this.imageUrl,
    required this.createdAt,
  });

  factory ContentItem.fromJson(Map<String, dynamic> json) {
    return ContentItem(
      id: json['id'] ?? '',
      title: json['title'] ?? 'No Title',
      description: json['description'] ?? 'No Description',
      imageUrl: json['imageUrl'] ?? '',
      createdAt: DateTime.parse(json['createdAt'] ?? DateTime.now().toIso8601String()),
    );
  }
}

class ContentScreen extends StatefulWidget {
  final String? initialIP;
  
  ContentScreen({this.initialIP});
  
  @override
  _ContentScreenState createState() => _ContentScreenState();
}

class _ContentScreenState extends State<ContentScreen> {
  List<ContentItem> contentItems = [];
  bool isLoading = true;
  String error = '';
  bool isRefreshing = false;
  String currentIP = '10.185.32.235'; // Your computer's IP
  final int port = 2148;

  // ✅ CORRECT: This should include /api/content
  String get apiBase => 'http://$currentIP:$port/api/content';

  @override
  void initState() {
    super.initState();
    
    // Use initial IP if provided
    if (widget.initialIP != null) {
      currentIP = widget.initialIP!;
    }
    
    _autoDetectServer();
  }

  // Auto-detect server IP
  Future<void> _autoDetectServer() async {
    print('🔄 Starting auto-detection...');
    
    final possibleIPs = [
      '10.185.32.235',  // Your current IP
      '10.0.2.2',       // Android emulator
      'localhost',       // iOS simulator
      '127.0.0.1',      // Localhost alternative
      '192.168.1.100',  // Common home network
      '192.168.0.100',  // Common home network
    ];
    
    for (String ip in possibleIPs) {
      try {
        print('🔍 Testing IP: $ip:$port');
        final testUrl = 'http://$ip:$port/api/health';
        final response = await http.get(Uri.parse(testUrl)).timeout(Duration(seconds: 3));
        
        if (response.statusCode == 200) {
          print('✅ Server found at: $ip:$port');
          setState(() {
            currentIP = ip;
          });
          await _saveIP(ip);
          fetchContent();
          return;
        }
      } catch (e) {
        print('❌ Failed to connect to: $ip:$port - $e');
      }
    }
    
    // If no server found, try with default IP
    print('⚠️ No server auto-detected, using default: $currentIP:$port');
    fetchContent();
  }

  // Save IP to shared preferences
  Future<void> _saveIP(String ip) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('server_ip', ip);
    print('💾 Saved IP: $ip');
  }

  // Show IP change dialog
  Future<void> _showIPDialog() async {
    final controller = TextEditingController(text: currentIP);
    
    final newIP = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Change Server IP'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Current: $currentIP:$port', style: TextStyle(fontSize: 12)),
            SizedBox(height: 15),
            TextField(
              controller: controller,
              decoration: InputDecoration(
                hintText: 'Enter new IP address',
                labelText: 'IP Address',
                border: OutlineInputBorder(),
                prefixText: 'http://',
                suffixText: ':$port',
              ),
            ),
            SizedBox(height: 10),
            Container(
              padding: EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.blue[50],
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('💡 How to find IP:', style: TextStyle(fontWeight: FontWeight.bold)),
                  SizedBox(height: 5),
                  Text('Windows: Open cmd → type "ipconfig"', style: TextStyle(fontSize: 12)),
                  Text('Mac: Open Terminal → type "ifconfig"', style: TextStyle(fontSize: 12)),
                  Text('Look for "IPv4 Address"', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (controller.text.isNotEmpty) {
                Navigator.pop(context, controller.text);
              }
            },
            child: Text('Connect'),
          ),
        ],
      ),
    );
    
    if (newIP != null && newIP.isNotEmpty) {
      setState(() {
        currentIP = newIP;
        isLoading = true;
        error = '';
      });
      await _saveIP(newIP);
      fetchContent();
    }
  }

  Future<void> fetchContent() async {
  try {
    print('🔄 Fetching from: $apiBase');
    
    if (!isRefreshing) {
      setState(() {
        isLoading = true;
        error = '';
      });
    }

    // ✅ FIRST: Test if server is reachable with health endpoint
    final healthUrl = 'http://$currentIP:$port/api/health';
    print('🔍 Testing server health: $healthUrl');
    
    try {
      final healthResponse = await http.get(Uri.parse(healthUrl)).timeout(Duration(seconds: 5));
      print('✅ Server health: ${healthResponse.statusCode}');
      if (healthResponse.statusCode != 200) {
        setState(() {
          error = 'Server is running but returned error: ${healthResponse.statusCode}\n\nHealth URL: $healthUrl';
        });
        return;
      }
    } catch (healthError) {
      print('❌ Server health check failed: $healthError');
      setState(() {
        error = 'Cannot reach server at: $currentIP:$port\n\nError: $healthError\n\nMake sure:\n• Backend is running on port $port\n• IP address is correct: $currentIP\n• Both devices on same WiFi';
      });
      return;
    }

    // ✅ SECOND: Now try to fetch content
    print('📡 Fetching content from: $apiBase');
    final response = await http.get(Uri.parse(apiBase)).timeout(Duration(seconds: 10));

    print('✅ Content response status: ${response.statusCode}');
    
    if (response.statusCode == 200) {
      final Map<String, dynamic> data = json.decode(response.body);
      
      if (data['success'] == true) {
        List<dynamic> items = data['data'];
        setState(() {
          contentItems = items.map((item) => ContentItem.fromJson(item)).toList();
        });
        print('✅ Successfully loaded ${contentItems.length} items');
      } else {
        setState(() {
          error = 'Server API error: ${data['message']}';
        });
      }
    } else {
      setState(() {
        error = 'HTTP Error ${response.statusCode} from: $apiBase\n\nServer is reachable but content endpoint failed.\nCheck if backend has /api/content route.';
      });
    }
  } catch (e) {
    print('❌ Final error: $e');
    setState(() {
      error = 'Connection failed!\n\nTrying: $apiBase\n\nError: $e\n\nSteps to fix:\n1. Check backend is running\n2. Verify IP: $currentIP\n3. Check port: $port\n4. Same WiFi network';
    });
  } finally {
    setState(() {
      isLoading = false;
      isRefreshing = false;
    });
  }
}

  Future<void> _refreshContent() async {
    setState(() {
      isRefreshing = true;
    });
    await fetchContent();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('📱 Content App'),
            Text(
              'Server: $currentIP:$port',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
            ),
          ],
        ),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: Icon(Icons.settings),
            onPressed: _showIPDialog,
            tooltip: 'Change Server IP',
          ),
          IconButton(
            icon: Icon(Icons.refresh),
            onPressed: isLoading ? null : _refreshContent,
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: _buildBody(),
      backgroundColor: Colors.grey[50],
    );
  }

  Widget _buildBody() {
    if (isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
            ),
            SizedBox(height: 20),
            Text(
              'Connecting to Server...',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey[600],
              ),
            ),
            SizedBox(height: 10),
            Text(
              '$currentIP:$port',
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[500],
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      );
    }

    if (error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.wifi_off,
                size: 80,
                color: Colors.orange,
              ),
              SizedBox(height: 20),
              Text(
                'Connection Failed',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.orange[800],
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 15),
              Container(
                padding: EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color.fromARGB(255, 224, 224, 224)),
                ),
                child: Column(
                  children: [
                    Text(
                      'Trying to connect to:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'http://$currentIP:$port',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 16,
                        color: Colors.blue[700],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 15),
              Text(
                error,
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey[700],
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 25),
              Column(
                children: [
                  ElevatedButton(
                    onPressed: fetchContent,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(horizontal: 30, vertical: 12),
                    ),
                    child: Text('Try Again'),
                  ),
                  SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: _showIPDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.orange,
                      foregroundColor: Colors.white,
                    ),
                    child: Text('Change Server IP'),
                  ),
                  SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: _autoDetectServer,
                    child: Text('Auto-Detect Server'),
                  ),
                ],
              ),
              SizedBox(height: 20),
              Container(
                padding: EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: Colors.blue[50],
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Text(
                      '🔧 Troubleshooting:',
                      style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue[800]),
                    ),
                    SizedBox(height: 10),
                    Text(
                      '1. Check backend is running on port $port\n'
                      '2. Verify IP address: $currentIP\n'
                      '3. Ensure same WiFi network\n'
                      '4. Try "Auto-Detect Server" above',
                      style: TextStyle(fontSize: 12, color: Colors.blue[700]),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (contentItems.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.inbox_outlined,
              size: 80,
              color: Colors.grey[400],
            ),
            SizedBox(height: 20),
            Text(
              'No Content Available',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.grey[600],
              ),
            ),
            SizedBox(height: 10),
            Text(
              'Server: $currentIP:$port\nAdd content through admin panel',
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[500],
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 25),
            ElevatedButton(
              onPressed: _refreshContent,
              child: Text('Check for New Content'),
            ),
            SizedBox(height: 10),
            TextButton(
              onPressed: _showIPDialog,
              child: Text('Change Server Settings'),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        // Server info banner
        Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: 10, horizontal: 16),
          color: Colors.green[50],
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.check_circle, size: 16, color: Colors.green),
                  SizedBox(width: 8),
                  Text(
                    'Connected: $currentIP:$port',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.green[700],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Text(
                '${contentItems.length} items',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.green[700],
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refreshContent,
            backgroundColor: Colors.white,
            color: Colors.blue,
            child: ListView.builder(
              itemCount: contentItems.length,
              itemBuilder: (context, index) {
                final item = contentItems[index];
                return ContentCard(item: item);
              },
            ),
          ),
        ),
      ],
    );
  }
}

class ContentCard extends StatelessWidget {
  final ContentItem item;

  const ContentCard({Key? key, required this.item}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.all(12),
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Image
          ClipRRect(
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(12),
              topRight: Radius.circular(12),
            ),
            child: Container(
              height: 200,
              child: item.imageUrl == null || item.imageUrl.isEmpty
                  ? Container(
                      color: Colors.grey[200],
                      height: 200,
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.image, size: 50, color: Colors.grey[400]),
                            SizedBox(height: 8),
                            Text(
                              'No Image',
                              style: TextStyle(
                                color: Colors.grey[500],
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : CachedNetworkImage(
                      imageUrl: item.imageUrl,
                      fit: BoxFit.cover,
                      placeholder: (context, url) => Container(
                        color: Colors.grey[200],
                        child: Center(
                          child: CircularProgressIndicator(),
                        ),
                      ),
                      errorWidget: (context, url, error) => Container(
                        color: Colors.grey[200],
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.error_outline,
                              color: Colors.red,
                              size: 40,
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Image load failed',
                              style: TextStyle(
                                color: Colors.red,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          
          // Content
          Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title
                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[800],
                  ),
                ),
                
                SizedBox(height: 8),
                
                // Description
                Text(
                  item.description,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey[600],
                    height: 1.4,
                  ),
                ),
                
                SizedBox(height: 12),
                
                // Date
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.blue[50],
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Added: ${_formatDate(item.createdAt)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.blue[700],
                      fontWeight: FontWeight.w500,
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

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }
}