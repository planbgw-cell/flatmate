abstract final class RouteNames {
  static const splash = '/splash';
  static const login = '/login';
  static const signUp = '/signup';
  static const home = '/home';
  static const feedDetail = '/feed/detail';
  static const feedDetailById = '/feed/detail/:id';
  static const shareFeed = '/share/feed/:id';
  static const community = '/community';
  static const around = '/around';
  static const favorites = '/favorites';
  static const search = '/search';
  static const notices = '/notices';
  static const noticeDetail = '/notices/detail';

  /// Notice by id (push / 알림함); loads the list since there is no detail API.
  static const noticeById = '/notice/:id';

  /// 인앱 알림함 (home bell).
  static const notifications = '/notifications';
  static const myPage = '/mypage';
  static const profileEdit = '/mypage/profile-edit';
  static const blockedUsers = '/mypage/blocked';
  static const postCreateRealEstate = '/post/create/real-estate';
  static const postCreateJob = '/post/create/job';
  static const postCreateGeneral = '/post/create/general';
  static const postCreateCommunity = '/post/create/community';

  /// 채팅 tab (shell branch); rooms stay on the root navigator.
  static const chat = '/chat';
  static const chatRoom = '/chat/room/:roomId';
  static const locationMapPicker = '/location/map-picker';

  /// Picker that only returns the dong (signup onboarding).
  static const locationMapPickerResult = '$locationMapPicker?apply=false';

  static String chatRoomPath(String roomId) => '/chat/room/$roomId';
  static String loginPath([String? from]) => from == null
      ? login
      : Uri(path: login, queryParameters: {'from': from}).toString();
  static String shareFeedPath(String id) => '/share/feed/$id';
  static String feedDetailPath(String id) => '/feed/detail/$id';
  static String noticeByIdPath(int id) => '/notice/$id';
}
