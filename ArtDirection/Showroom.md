# 店舗と車のイラスト

人物の輪郭や車のタイヤを強調した、大人向けのデフォルメ表現。人物と背景には組み込みの imagegen を使用。採用した生成プロンプトを以下に記載。

## 車体

[VehicleArtwork.swift](../UsedCarCity/VehicleArtwork.swift) で Core Graphics を使って描画する。通常の63車種には個別の設計値を持たせた。年次モデルは25系列の設計と発売年から車高、ホイールベース、ピラー、灯火類、ホイールを決める。個体の塗装は在庫IDで決まり、同じ在庫であれば並べ替えても変化しない。車種図鑑の画像は標準塗装。

車は左向きの真横の構図で統一する。車体とタイヤを縦横同じ倍率で描き、車種ごとのシルエットとホイールの形を保つ。

人物と同じ濃紺の輪郭と、先端が細くなるハイライトを使う。光源はボンネット側の斜め上に置く。ドア下部の影は後輪に向かってせり上がり、ホイールアーチは上縁に光を、内側に深い影を置く。窓には青緑の空とシートの影を重ね、リムの内側には路面からの反射光を入れる。大きく表示する場面では車体の座標に固定した細かな紙の粒子を重ねる。

丸目の軽にはクリーム色のルーフとホイールキャップ、SUVにはフェンダーの張り出しとルーフレール、クーペにはブレーキキャリパーを描く。ラックや架装のある車では標準のレールを隠す。

工房では「現在」と「仕上がり」の両方で施工後の装備に合わせて表示倍率と接地位置を決める。屋根が高くなる改造でも、切り替えたときに車体の大きさとタイヤの位置が変わらない。

外装状態と商品化状態を元に汚れ、光沢、装備を描く。整備や改造の予想図は施工見積もりの仕上がり状態とグレードから作る。施工中の予想図は発注済みプロジェクトの目標値を使う。機関の未判明の故障情報は描画に使わない。車両の描画には画像生成サービスやネット接続は不要。

## 人物と背景

[Showroom](../UsedCarCity/Assets.xcassets/Showroom) に4列4行の人物シートを左上から行ごとに分割して収録。Guest0〜15 は来店客。Crew0〜3 は浜岡ナオの表情差分、Crew4〜15 は店員。ShowroomLot は展示場の背景。

### Guest

Single square TRANSPARENT game sprite sheet in EXACTLY 4 COLUMNS x 4 ROWS perfectly aligned invisible grid, with 16 completely separate cutout character busts. Stylish adult caricature illustrations in mid-century modern European comic style for a cozy indie tycoon game. Very stylized, slightly oversized heads and compact torsos, grown-up character design. Modern flat graphic shapes, bold dark indigo tapered outlines, subtle blocky 2-tone cel shading, restrained warm palette of deep teal navy terracotta warm ivory mustard. Small simple black dot or dash eyes, exaggerated angular noses, strongly individualized face shapes, expressive eyebrows, exaggerated swoopy hair silhouettes. Diverse friendly subtle smiles. Sophisticated, witty, distinctive. NO realism, no lifelike textures, no anime, no glossy eyes, no childish chibi. Look slightly right. Shoulders and head, no hands. Neatly aligned, transparent gutters around each silhouette, no touching, no outlines of boxes, no letters no text no borders. Cast of Japanese grown-up townspeople. Row 1 from left to right: woman age 35 angular chestnut bob ochre coat; man 32 tousled dark hair in navy hoodie; man 70 white moustache round glasses tan tweed; woman 42 hair tied up rust blouse. Row 2: outdoorsman age 44 in green cap burnt orange anorak light stubble; woman 38 outdoors in teal bucket hat yellow parka; cheerful broad father 40 in plaid shirt beard; elegant woman 39 in checked scarf grey wool coat. Row 3: technician 45 in blue work cap workwear; assured businesswoman 37 tailored blazer low ponytail; middle aged male executive 54 in rectangular glasses suit and tie; automotive enthusiast 32 black leather jacket. Row 4: outdoorsy woman 35 rust red knit beanie and moss parka; elegant older lady 64 short wavy silver hair in lavender cardigan; smiling chef 42 hair dark chef hat white jacket red apron; stylish woman 34 wavy black hair brown skin in terracotta blazer.

### Crew

Single square TRANSPARENT game sprite sheet in EXACTLY 4 COLUMNS x 4 ROWS perfectly aligned invisible grid, with 16 completely separate cutout character busts. Stylish adult caricature illustrations in mid-century modern European comic style for a cozy indie tycoon game. Very stylized, slightly oversized heads and compact torsos, grown-up character design. Modern flat graphic shapes, bold dark indigo tapered outlines, subtle blocky 2-tone cel shading, restrained warm palette of deep teal navy terracotta warm ivory mustard. Small simple black dot or dash eyes, exaggerated angular noses, strongly individualized face shapes, expressive eyebrows, exaggerated swoopy hair silhouettes. Diverse friendly subtle smiles. Sophisticated, witty, distinctive. NO realism, no lifelike textures, no anime, no glossy eyes, no childish chibi. Look slightly right. Shoulders and head, no hands. Neatly aligned, transparent gutters around each silhouette, no touching, no outlines of boxes, no letters no text no borders. Japanese dealership employees. First row four different expressions of the same woman age 35, store manager in navy blue blazer white shirt ochre silk scarf short straight black bob, looking slightly right: composed greeting; broad warm smile; thoughtful; concerned. Second row four different Japanese male staff age 30-49, individual features: side parted hair navy sales suit, brushed back hair light blue shirt, round glasses gray blazer, blue workwear mechanic. Third row four different Japanese women staff age 32-47: ponytail tailored jacket, dark chestnut shoulder length hair blue blouse, glasses business suit, navy workwear mechanic with cap. Fourth row four veteran staff 50-58: man silver hair in slate suit, woman short cropped hair in taupe blazer, man neatly trimmed beard dark teal mechanic, woman low bun in charcoal suit.

### ShowroomLot

Create an exquisite wide horizontal 2:1 environment background plate for a premium automotive illustration. Modern Japanese seaside dealership display forecourt, facing across the bay. There are absolutely NO VEHICLES or people or text in this picture. Art direction: sophisticated Japanese mid-century travel poster meets modern architectural editorial illustration, crisply separated planar vector shapes with subtle printed grain, a restrained grown-up palette of blue gray, desaturated deep teal, warm ivory, golden afternoon sunlight, long soft shadows. Completely level SIDE ELEVATION camera. A large area of totally clear unoccupied smooth warm light gray concrete display deck across FULL lower 40 percent, no parking lines, no lane markings, no foreground objects, only a subtle long diagonal cast shadow along the bottom left edge. A low metal railing across horizon at 60 percent image height, beyond it a narrow strip of still blue sea, distant layered hazy mountains, a delicate distant Japanese bay suspension bridge on right, spare tall modern buildings left in the distance. One sculptural windswept evergreen pine and a sliver of modernist concrete architecture frame the extreme left edge. Upper 45 percent peaceful pale soft blue sky with a few elegant wisps of warm pale clouds. Refined screen printed graphic quality, cinematic, broad shapes, very restrained color. No text or border. Used behind side view car silhouettes, keep center and ground very empty. Avoid cutesy cartoon, avoid anime, avoid photorealism. 
