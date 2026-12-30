# Sơ đồ kèm báo cáo rà soát Sovo Mobile

Mốc đọc: `c8dd8a2c` (nhánh `task/sovo-mobile-figcraft-20261219`). Sơ đồ vẽ từ đọc code, chưa chạy app (NOT RUN). Xem [README.md](README.md) để biết bằng chứng `file:dòng` của từng nút.

## SOCCO-272: Điều hướng hiện tại

Thứ tự tab là thứ tự đang có trong code (`mobile/lib/presentation/soco_bottom_navigation.dart:33-48`). Sơ đồ chỉ ghi nhận, không đề xuất đổi thứ tự tab.

```mermaid
flowchart TD
  subgraph ENTRY["Điểm vào"]
    M["main.dart: Api.restore()"] --> G{"Có phiên?"}
    PM["demo/preview_main.dart: DemoApi"] --> HS
    QA["demo/qa_preview_main.dart: debug, API 127.0.0.1, ?auth=1"] --> G
    HUB["demo/preview_hub_main.dart: chỉ web"] --> HUBS["4 cảnh riêng: login, feed, chat, call"]
    G -- "không" --> AUTH["AuthScreen"]
    G -- "có" --> HS["HomeShell: IndexedStack, 1 route"]
    AUTH -- "đăng nhập" --> HS
    AUTH -- "nút Demo" --> DEMO["HomeShell + DemoApi"]
    HS -- "Đăng xuất" --> AUTH
  end
  subgraph NAV["Thanh tab trong code"]
    T1["1 Tin nhắn"] --- T2["2 Bạn bè"] --- T3["3 Bảng tin"] --- T4["4 Chợ"] --- T5["5 Cá nhân"]
  end
  HS --> NAV
  subgraph CHAT["Tab Tin nhắn"]
    T1 --> CL["Danh sách hội thoại"]
    CL --> CV["Hội thoại mở tại chỗ, không phải route"]
    CV -- "vuốt mép hoặc nút back" --> CL
    CV --> CALL["showCallSurface"]
    CALL -- "API thật" --> SNK["SnackBar: chưa hỗ trợ"]
    CALL -- "DemoApi" --> CDLG["Dialog gọi giả lập"]
    CV --> VP["push FeedVisitorProfile"]
  end
  subgraph CONTACT["Tab Bạn bè"]
    T2 --> C0["Bạn bè"]
    C0 --> C1["Nhóm chat"]
    C0 --> C2["Lời mời"]
    C0 --> C3["Cuộc gọi"]
    C0 --> C4["Khám phá"]
    C0 --> C5["Dịch AI"]
  end
  subgraph FEED["Tab Bảng tin"]
    T3 --> FD["FeedScreen"]
    FD --> PD["Dialog chi tiết bài"]
    FD --> SC["push FeedStoryCreateSheet"]
  end
  subgraph MARKET["Tab Chợ"]
    T4 --> MK["MarketScreen"]
    MK --> MD["push SP, Shop, Theo dõi đơn"]
  end
  subgraph PROFILE["Tab Cá nhân"]
    T5 --> PR["ProfileScreen"]
    PR --> SEC["push SecuritySessionsScreen"]
    PR --> QR["Sheet QR, camera"]
  end
  subgraph DISC["Quanh đây: SocoTab.discover, không có trên thanh tab"]
    HX["Nút la bàn ở header"] --> EX["ExploreScreen"]
    FAB["FAB phiên dịch"] --> EXI["Explore: mục Phiên dịch"]
    EX --> MAP["push SocoMapView"]
    EX -- "explore-back" --> PREV["Tab trước đó"]
  end
  HS --> HX
  HS --> FAB
  HS --> NOTI["Sheet thông báo trong app"]
  NOTI --> CV
  NOTI --> FD
  NOTI --> C2
  HS --> GS["push GlobalSearchScreen"]
  DL["Deep link, push notification"] -. "không có" .-> HS
```

## SOCCO-286: Lối vào phiên dịch

```mermaid
flowchart LR
  FAB["FAB dịch"] --> EXP["Explore: mục Phiên dịch"]
  HDR["Nút la bàn ở header"] --> EXA["Explore: Tất cả"] --> EXP
  EXP --> IS["InterpretationScreen hiển thị tại chỗ"]
  IS --> AUTO["Tự động: session + WebSocket backend"]
  IS --> MAN["Thủ công, Lắng nghe: speech_to_text + /api/translate + TTS"]
  IS --> FACE["Đối mặt: dialog toàn màn hình"]
  IS --> HIST["Lịch sử: lưu trên máy, 10 bản ghi"]
  CON["Tab Bạn bè"] --> MORE["Menu Thêm"] --> CTS["Dịch AI: cài đặt dịch cuộc gọi"]
  CTS -. "không nơi nào đọc lại" .-> CALL["Cuộc gọi: không có phụ đề"]
  DEMO["Nút Demo, preview_main, test"] -.-> FAB
```

Trên `main` (`fc932eb`), phiên dịch mở bằng dialog phủ (`showLiveInterpretation`) thay vì hiển thị trong Explore.

## SOCCO-288: Phụ thuộc giữa module

Nút là nhóm module; số trên cạnh là số cạnh `import`/`export`. Cạnh đứt `VP` là vi phạm `docs/engineering/FLUTTER_STRUCTURE.md` hoặc tạo vòng giữa hai module. Nhóm gốc: `app` = main, app, home_shell; `inf` = api, theme, widgets, localization, language_picker, auth_copy; `rdemo` = demo.dart; `scr` = 29 file màn hình và helper còn lại.

```mermaid
graph LR
  APP[root:app 3]; SCR[root:screens 29]; INF[root:infra 6<br/>api/theme/widgets/l10n]; RDEMO[demo.dart]
  CORE[core 12]; PRES[presentation 29]; STATE[state 1]; DATA[data 3]; MODELS[models 12]; DEMO[demo/ 3]
  FCHAT[f/chat 18]; FFEED[f/feed 10]; FINT[f/interpretation 5]; FMED[f/media 2]; FPROF[f/profile 2]; FSRCH[f/search 1]; FSET[f/settings 1]
  APP -->|9| SCR; APP -->|9| INF; APP -->|6| PRES; APP -->|3| CORE; APP -->|2| STATE; APP -->|2| FFEED; APP -->|1| FSRCH; APP -->|1| DATA
  APP -.->|VP 1 demo trong production| RDEMO
  SCR -->|79| INF; SCR -->|28| PRES; SCR -->|26| CORE; SCR -->|14| FCHAT; SCR -->|12| FFEED; SCR -->|7| STATE; SCR -->|3| DATA
  SCR -->|2| FPROF; SCR -->|1| FINT; SCR -->|1| FMED; SCR -->|1| FSET; SCR -->|1| MODELS
  PRES -->|36| INF; PRES -->|8| MODELS; PRES -->|5| CORE; PRES -->|2| STATE; PRES -->|1| DATA
  PRES -.->|VP 4 vòng| SCR; PRES -.->|VP 4| FCHAT; PRES -.->|VP 1| FFEED
  INF -->|3| CORE; INF -.->|VP 1| DATA; INF -.->|VP 1| STATE
  CORE -.->|VP 5| INF
  STATE -->|1| DATA; STATE -->|1| MODELS; STATE -->|1| INF
  DATA -->|2| INF; DATA -->|1| MODELS
  MODELS -->|1 api.dart| INF
  RDEMO -->|1| INF
  DEMO -->|4| INF; DEMO -->|4| SCR; DEMO -->|3| RDEMO; DEMO -->|2| APP; DEMO -->|1| STATE
  FCHAT -->|25| INF; FCHAT -->|11| CORE; FCHAT -->|1 nợ| STATE
  FCHAT -.->|VP 1| PRES; FCHAT -.->|VP 1| SCR
  FFEED -->|10| INF; FFEED -->|10| CORE; FFEED -->|2 nợ| DATA; FFEED -->|1 qua barrel| FMED
  FFEED -.->|VP 2| PRES; FFEED -.->|VP 1| SCR
  FINT -->|3| INF
  FMED -->|2| CORE; FMED -->|1| INF
  FPROF -->|2| CORE; FPROF -->|2| INF; FPROF -.->|VP 1 không qua barrel| FFEED
  FSRCH -->|4| INF; FSRCH -->|1| MODELS; FSRCH -.->|VP 1| PRES; FSRCH -.->|VP 1| SCR
  FSET -->|3| INF
```

Cách đo (ĐÃ XÁC MINH): parse `import`, `export`, `part` trong 138 file `mobile/lib/**/*.dart` tại `c8dd8a2c`, ra 481 cạnh (468 import, 13 export, 0 part). Không có vòng ở mức file (Tarjan SCC); các vòng chỉ xuất hiện khi gộp theo module.
