import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../appdefine.dart';
import '../../services/appmanager.dart';
import '../../services/audio_service.dart';
import '../../services/peer_service.dart';
import '../../services/socket_io_service.dart';

class FamilyTalkPage extends StatefulWidget {
  @override
  _FamilyTalkPageState createState() => _FamilyTalkPageState();
}

class _FamilyTalkPageState extends State<FamilyTalkPage>
    with WidgetsBindingObserver, SocketIOServiceDelegate {
  bool _init = true;
  bool _active = true;
  Peer peer = Peer();
  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();
  bool _hasRemoteVideo = false;

  SocketIOService socketservice = SocketIOService();
  AudioService audio = AudioService();

  String _statusImage = '';
  bool _talking = false;
  Timer? _rusuTimer;

  bool isconnect = true;
  bool isrecording = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    print('familytalk initState');
    socketservice.delegate2 = this;
    peer.onStateChange = _onStateChange;
    peer.onLocalStream = _onLocalStream;
    peer.onOffer = _onOffer;
    peer.onAnswer = _onAnswer;
    peer.onAddRemoteStream = _onAddRemoteStream;
    peer.onIceCandidate = _onIceCandidate;
  }

  @override
  Future<void> didChangeDependencies() async {
    super.didChangeDependencies();

    print('family didChangeDependencies');

    if (_init) {
      _init = false;
      AppManager.setStatusBarHidden(false);
      await _initRenderers();
    }

    print('発信中 ' + AppManager.selectUser!.id);
    _call();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    print("family talk life cycle state -> ${state}");
    // setState(() {
    //   _notification = state;
    // });
    if (state == AppLifecycleState.resumed) {

    } else if (state == AppLifecycleState.paused) {
      if (AppManager.status == AppStatus.Call) {
        _close();
      }
    }
  }

  @override
  void deactivate() {
    print('family deactivate');
    // WidgetsBinding.instance.removeObserver(this);
    super.deactivate();
    _active = false;
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    socketservice.delegate2 = null;
    AppManager.setStatusBarHidden(true);
  }

  @override
  void dispose() {
    print('family talk dispose');
    WidgetsBinding.instance.removeObserver(this);
    // _localRenderer.dispose();
    // _remoteRenderer.dispose();
    _stopRusuTimer();
    super.dispose();
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
  }

  Future<void> _call() async {
    _statusImage = ImageName.connecting;
    _setAppStatus(AppStatus.Call);
    await audio.call();
    socketservice.io.emit("call", [AppManager.selectUser!.id]);

    _rusuTimer = Timer.periodic(const Duration(milliseconds: AppDefine.absenceSec1), (Timer timer) {
      if (!_active || AppManager.status == AppStatus.Talk) {
        print('[DEBUG PRINT]  rusu timer in talk');
        return;
      }
      setState(() {
        _statusImage = ImageName.rusu;
      });

      _rusuTimer = Timer.periodic(Duration(milliseconds: AppDefine.absenceSec2), (Timer timer) {
        _close();
      });
    });
  }

  void _stopRusuTimer() {
    if (_rusuTimer != null) {
      _rusuTimer!.cancel();
      _rusuTimer = null;
    }
  }

  void _startTalk() {
    _statusImage = '';
    _setAppStatus(AppStatus.Talk);
    audio.stopCall();
  }

  Future<void> _notConnect(String connectStatus) async {
    await audio.stopCall();
    _statusImage = '';
    _setAppStatus(AppStatus.None);
    if (connectStatus == '1') {
      AppManager.toast("呼び出し先が不在です", bgColor: Colors.blue);
    } else {
      AppManager.toast("通話中です", bgColor: Colors.blue);
    }
    _close();
  }

  void _callRejected() {
    audio.stopCall();
    _statusImage = '';
    _setAppStatus(AppStatus.None);
    AppManager.toast("切断されました", bgColor: Colors.blue);
    _close();
  }

  void _receiveHangup(String from) {
    AppStatus newStatus = AppStatus.None;

    if (AppManager.talkId1 == from) {
      AppManager.talkId1 = "";
      _setAppStatus(newStatus);
      _endTalk();
    }

  }

  void _callEndButton() {
    if (!socketservice.connected) {
      audio.stopCall();
      audio.stopRingtone();
      _close();
      return;
    }

    if (AppManager.status == AppStatus.Call) {
      _cancelcall();
    } else {
      if (AppManager.status == AppStatus.Multi) {
        var sendData = {
          "id2": "threewayToCall",
          "from": AppManager.talkId1,
          "to": AppManager.talkId2
        };
        socketservice.io.emit("talk", [sendData]);
      }
      _hangup();
    }
  }

  void _cancelcall() {
    _setAppStatus(AppStatus.None);
    socketservice.io.emit("call_cancel", [AppManager.selectUser!.id]);
    audio.stopCall();
    _close();
  }

  void _endTalk() {
    // recording 終了
    setState(() {
      _hasRemoteVideo = false;
    });

    peer.close();
    _close();
  }

  void _close() {
    _stopRusuTimer();
    AppManager.selectUser = null;
    Navigator.of(context).pop();
  }

  void _hangup() {
    if (AppManager.holdId == AppManager.selectUser!.id) {
      // 保留中は通話終了
      AppManager.holdId = '';
      socketservice.io.emit("hold_end", [AppManager.selectUser!.id]);
    } else if (AppManager.holdedId == AppManager.talkId1) {
      // 保留中は通話終了
      AppManager.holdedId = '';
      socketservice.io.emit("holded_end", [AppManager.talkId1]);
    } else if (_talking) {
      // 通話中は通話終了
      socketservice.io.emit("hangup", []);
    }

    AppManager.talkId1 = '';
    AppManager.talkId2 = '';

    var newStatus = AppStatus.None;
    _setAppStatus(newStatus);

    _endTalk();
  }

  void _changeCamera() {
    peer.switchCamera();
  }

  void _setAppStatus(newstatus) {
    AppManager.status = newstatus;

    bool talking = false;

    if (newstatus == AppStatus.Talk ||
        newstatus == AppStatus.Multi ||
        newstatus == AppStatus.MultiToTalk) {
      talking = true;
    }

    setState(() {
      _talking = talking;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Size size = MediaQuery.of(context).size;
    var smallButtonSize = 32.0;
    var button1Width = 110.0;
    if (size.width <= 320) {
      button1Width = 80;
    }
    var button1Height = button1Width / 335 * 182;
    var statusImageSize = min(size.width / 2, 300.0);

    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final viewInsets = MediaQuery.of(context).viewInsets;
          final viewPadding = MediaQuery.of(context).padding;
          final topOffset = viewInsets.top + viewPadding.top;
          final leftOffset = viewInsets.left + viewPadding.left + 12;
          final bottomOffset = viewInsets.bottom + viewPadding.bottom;
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (!_talking && !_hasRemoteVideo && AppManager.status != AppStatus.Response)
                InkWell(
                  onTap: () {
                    _close();
                  },
                  child: Container(),
                ),
              Positioned(
                top: 0,
                left: 0,
                height: size.height,
                width: size.width,
                child: RTCVideoView(_remoteRenderer, mirror: false, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,),
              ),
              Positioned(
                bottom: 20,
                right: 0,
                height: size.height / 4,
                width: size.height / 4 / 3 * 2,
                child: RTCVideoView(_localRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,),
              ),
              if (_talking)
                Positioned(
                  top: topOffset,
                  left: leftOffset,
                  width: constraints.maxWidth - (leftOffset * 2),
                  height: 60,
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        GestureDetector(
                          onTap: () {
                            _changeCamera();
                          },
                          child: SizedBox(
                            width: smallButtonSize,
                            height: smallButtonSize,
                            child: Image.asset("assets/images/talk/btn-change_my_camera.png"),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            GestureDetector(
                              onTap: () {
                                _changeCamera();
                              },
                              child: SizedBox(
                                width: smallButtonSize,
                                height: smallButtonSize,
                                child: Image.asset("assets/images/talk/btn-change_my_camera.png"),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                bottom: 16.0,
                left: 0,
                width: size.width,
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      GestureDetector(
                        onTap: () {
                          _callEndButton();
                        },
                        child: SizedBox(
                          width: button1Width,
                          height: button1Height,
                          child: Image.asset("assets/images/talk/btn-callend.png"),
                        ),
                      ),
                    ],
                ),
              ),
              if (_statusImage.isNotEmpty)
                Positioned(
                  top: size.height / 2 - (statusImageSize / 2),
                  left: size.width / 2 - (statusImageSize / 2),
                  height: statusImageSize,
                  width: statusImageSize,
                  child: Image.asset(_statusImage),
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  void onAppMessage(data) {
    String message = data['message'];
    print('familytalk app message $message');
    if (message == 'call_accept') {
      if (data["udid"] == null) {
        return;
      }
      if (data["udid"] == AppManager.selectUser!.id) {}
    } else if (message == 'not_connect') {
      if (data["info"] == null) {
        return;
      }
      _notConnect(data["info"]);
    } else if (message == 'call_reject') {
      if (data["udid"] == null) {
        return;
      }
      if (AppManager.selectUser!.id == data["udid"]) {
        _callRejected();
      }
    } else if (message == 'talk_end') {
      if (data["udid"] == null) {
        return;
      }
      _receiveHangup(data["udid"]);
    }
  }

  @override
  void onTalkMessage(data) {

  }

  @override
  void onMessage(data) {
    var id = data['id'];
  }

  @override
  void onCallResponse(to, sdp) {
    AppManager.talkId1 = to;
    peer.receiveOffer(to, sdp);
  }

  @override
  void onStartCommunication(to, sdp) {
    peer.receiveAnswer(to, sdp);
    _startTalk();
  }

  @override
  void onMessageIceCandidate(from, candidate) {
    print('iceCandidate $from');
    peer.receiveIceCandidate(from, candidate);
  }

  @override
  void onConnect() {
    setState(() => isconnect = true);
  }

  @override
  void onDisConnect() {
    setState(() => isconnect = false);
  }

  void _onStateChange(id, state) {
    if (id == AppManager.recordConnectId && state == RTCSignalingState.RTCSignalingStateStable) {
      // recsocket.send({"id": "startRecording"});
    }
  }

  void _onLocalStream(stream) {
    print('onlocal stream');
    _localRenderer.srcObject = stream;
  }

  void _onAddRemoteStream(id, stream) {
    print('onremote stream $id ' + AppManager.talkId1 + ', ' + AppManager.talkId2);
    if (id == AppManager.talkId1) {
      _remoteRenderer.srcObject = stream;
      setState(() {
        _hasRemoteVideo = true;
      });
    }
  }

  void _onOffer(data) {
    print('onoffer');
    // print(data);
    final args = {
      "id": "incomingCallResponse",
      "callResponse": "accept",
      "sdpOffer": data['sdp'],
      "from": data['id']
    };
    socketservice.io.emit("message", [args]);
  }

  void _onAnswer(data) {
    print('onanswer');
    final args = {
      "id": "answerResponse",
      "callResponse": "accept",
      "sdpAnswer": data['sdp'],
      "from": data['id']
    };
    socketservice.io.emit("message", [args]);
    _startTalk();
  }

  void _onIceCandidate(id, candidate) {
    final args = {
      "id": "onIceCandidate",
      "to": id,
      "name": id,
      "sender": id,
      "candidate": candidate
    };
    socketservice.io.emit("message", [args]);
  }
}
