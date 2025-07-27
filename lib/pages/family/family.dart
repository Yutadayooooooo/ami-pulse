import 'dart:convert';
import 'package:amiapp/helpers/widget_util.dart';
import 'package:amiapp/pages/family/familytalk.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import '../../notifiers/address_notifier.dart';
import '../../services/appmanager.dart';
import '../../services/socket_io_service.dart';
import '../setting/setting_page.dart';
import '../singin/signin_page.dart';

class FamilyPage extends StatefulWidget {
  @override
  _FamilyPageState createState() => _FamilyPageState();
}

class _FamilyPageState extends State<FamilyPage>
    with WidgetsBindingObserver, SocketIOServiceDelegate {

  bool _init = true;
  SocketIOService socketservice = SocketIOService();
  bool _isconnect = false;
  String _version = '1.0';

  @override
  void initState() {
    super.initState();
    print('family initState');
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]);
    AppManager.setStatusBarHidden(false);
    socketservice.delegate = this;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() async {
    super.didChangeDependencies();
    print('family didChangeDependencies');

    if (_init) {
      _init = false;

      var load = await AppManager.loadSetting();
      if (!load) {
        _logout();
      }
      _loadAddress();
      AppManager.requestPermission();
      socketservice.startConnectTimer();
      _version = await AppManager.appVersion();
    }
  }

  @override
  void dispose() {
    print('family dispose');
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    print(state);
    // setState(() {
    //   _notification = state;
    // });
    if (state == AppLifecycleState.resumed) {
      print('resumed');
      socketservice.reconnect = true;
      socketservice.startConnectTimer();
    } else if (state == AppLifecycleState.paused) {
      socketservice.reconnect = false;
      socketservice.stopTimer();
      socketservice.disconnect();
    }
  }

  void _loadAddress() {
    SharedPreferences.getInstance().then((prefs) {
      String? addressString = prefs.getString('address');
      // print(addressString);
      if (addressString != null) {
        var addressJson = json.decode(addressString);
        context.read<AddressStore>().setAddressList(addressJson);
      }
    });
  }

  Future<void> _logout() async {
    var prefs = await SharedPreferences.getInstance();
    await prefs.setBool('login', false);
    Navigator.of(context, rootNavigator: true)
        .pushReplacement(MaterialPageRoute(builder: (context) => SignInPage()));
  }

  void _disconnect() {
    socketservice.stopTimer();
    socketservice.delegate = null;
    socketservice.reconnect = false;
    socketservice.disconnect();
    setState(() {
      _isconnect = false;
    });
  }

  Future<void> _toSetting() async {
    _disconnect();
    context.read<AddressStore>().clear();
    final result = await Navigator.of(context, rootNavigator: true)
        .push(
        PageRouteBuilder(
          pageBuilder: (BuildContext context, Animation<double> animation1, Animation<double> animation2) {
            return SettingPage();
          },
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        )
    );
    socketservice.reconnect = true;
    socketservice.startConnectTimer();
  }

  @override
  Widget build(BuildContext context) {
    const iconSize = 50.0;
    const spanaSize = Size(55, 40);
    final Size size = MediaQuery.of(context).size;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) => Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const Material(color: Color.fromARGB(255, 104, 104, 104)),
            Positioned(
              bottom: iconSize + 20,
              left: 20,
              width: constraints.maxWidth - 40,
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WidgetUtil.normalButton('呼び出す', () async {
                      if (_isconnect) {
                        _tap();
                      } else {
                        await _showDialog();
                      }}, primaryColor: Colors.blue,),
                  ],
                ),
              ),
            ),
            Positioned(
              top: constraints.maxHeight - iconSize,
              left: 0,
              width: constraints.maxWidth,
              height: iconSize,
              // right: constraints.maxWidth,
              child: Container(
                color: Colors.transparent,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 30,
                          child: Image.asset(_isconnect
                              ? 'assets/images/led/ledG.png'
                              : 'assets/images/led/led2.png'),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 4.0),
                          child: Text(
                            '${_isconnect ? 'ON' : 'OFF'} LINE ',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(
                              left: 4.0, right: 4.0, top: 8.0),
                          child: Text(
                            'Ver. $_version',
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            _toSetting();
                          },
                          child: Image.asset(
                            'assets/images/spana2.png',
                            width: spanaSize.width,
                            height: spanaSize.height,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _tap() async {
    var list = context.read<AddressStore>().addressList;
    AppManager.selectUser = list[0];
    AppManager.status = AppStatus.Call;

    final talkResult = await Navigator.of(context, rootNavigator: true)
        .push(
        PageRouteBuilder(
          pageBuilder: (BuildContext context, Animation<double> animation1, Animation<double> animation2) {
            return FamilyTalkPage();
          },
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        )
    );
    socketservice.delegate = this;
  }

  @override
  void onAppMessage(data) {
    String message = data['message'];
    print('room app message $message');
    if (message == 'from_server') {
      if (data['productName'] == '%logined') {
        AppManager.toast("ログイン済のアカウントです。");
        return;
      }
      setState(() {
        _isconnect = true;
      });
    }
  }

  @override
  void onTalkMessage(data) {

  }

  @override
  void onMessage(data) {
    // TODO: implement onAppMessage
  }

  @override
  void onConnect() {
    var useType = "0";
    socketservice.delegatorLogin(useType);
  }

  @override
  void onDisConnect() {
    setState(() => _isconnect = false);
  }

  Future _showDialog() async {
    print('showdialog');
    var _ = await showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('確認'),
          content: Text('通話できません\n（サーバー接続エラー）'),
          actions: <Widget>[
            SimpleDialogOption(
              child: Text('OK'),
              onPressed: () {
                Navigator.pop(context);
              },
            ),
          ],
        );
      },
    );
  }
}
