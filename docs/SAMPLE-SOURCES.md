# 《像素拍档》样本照片来源清单（SOURCES）

用途：仅作游戏开发测试/演示样本。共 20 张，全部来自 Wikimedia Commons（开放许可）。
方法说明：Openverse API 本机出口被 Cloudflare 拦截（403），故全量改走任务允许的备选 Wikimedia Commons API；每张均按确切 File 标题调用 `action=query&prop=imageinfo&iiprop=url` 取原图直链下载，未用搜索缩略图猜 URL。每张下载后经 `file` 命令＋ Python PIL 复核（JPEG、尺寸、体积 >20KB、sha256 互不重复），并逐张目检图片实际内容与物种/花色一致后才登记。本地文件为原图等比缩放版（最长边 ≤1920px，JPEG 质量 88），原图直链见下表。

作者取自 Wikimedia Commons `imageinfo.extmetadata.Artist`（2026-12-02 查询）。游戏内「样本致谢」与 `game/samples/credits.json` 使用同一份名单。`sample_duck_01.jpg` 在本清单中，但当前试玩样本库（`game/samples/index.json`）未放入。

| 文件名 | 物种/花色 | 作者 | 来源页面 URL | 原图直链 | 许可 |
|---|---|---|---|---|---|
| sample_cat_tabby_01.jpg | 猫 / 狸花虎斑 | KanaaniStudies | https://commons.wikimedia.org/wiki/File:Kanaani_cat_Haifa_full_body_profile_Brooklyn_2025.jpg | https://upload.wikimedia.org/wikipedia/commons/4/4f/Kanaani_cat_Haifa_full_body_profile_Brooklyn_2025.jpg | CC BY-SA 4.0 |
| sample_cat_orange_01.jpg | 猫 / 橘猫 | Brian Adler | https://commons.wikimedia.org/wiki/File:Orange_Tabby_Full_Body.JPG | https://upload.wikimedia.org/wikipedia/commons/0/08/Orange_Tabby_Full_Body.JPG | Public domain |
| sample_cat_black_01.jpg（纠错替换） | 猫 / 纯黑 | Candeadly | https://commons.wikimedia.org/wiki/File:Black_cat_lying_on_a_blue_bed_quilt.jpg | https://upload.wikimedia.org/wikipedia/commons/c/c2/Black_cat_lying_on_a_blue_bed_quilt.jpg | CC BY 4.0 |
| sample_cat_white_01.jpg（纠错替换） | 猫 / 纯白 | Fuad Al-Qrize | https://commons.wikimedia.org/wiki/File:White_cat_on_concrete_stairs_-_01.jpg | https://upload.wikimedia.org/wikipedia/commons/3/3a/White_cat_on_concrete_stairs_-_01.jpg | CC BY 4.0 |
| sample_cat_calico_01.jpg（纠错替换） | 猫 / 三花 | Terragio67 | https://commons.wikimedia.org/wiki/File:Calico_cat,_-_Assisi,_Italy.jpg | https://upload.wikimedia.org/wikipedia/commons/0/01/Calico_cat%2C_-_Assisi%2C_Italy.jpg | CC BY-SA 4.0 |
| sample_cat_siamese_01.jpg（纠错替换） | 猫 / 暹罗（重点色） | Felinlove | https://commons.wikimedia.org/wiki/File:Siamese_cat,_chocolate_point.jpg | https://upload.wikimedia.org/wikipedia/commons/f/f4/Siamese_cat%2C_chocolate_point.jpg | CC BY-SA 4.0 |
| sample_dog_goldenretriever_01.jpg | 狗 / 金毛 | Edward（Boston, USA） | https://commons.wikimedia.org/wiki/File:Golden_Retriever_standing_Tucker.jpg | https://upload.wikimedia.org/wikipedia/commons/8/82/Golden_Retriever_standing_Tucker.jpg | CC BY 2.0 |
| sample_dog_labrador_01.jpg | 狗 / 黄色拉布拉多 | Djmirko（衍生；原文件 YellowLabradorLooking.jpg） | https://commons.wikimedia.org/wiki/File:YellowLabradorLooking_new.jpg | https://upload.wikimedia.org/wikipedia/commons/2/26/YellowLabradorLooking_new.jpg | CC BY-SA 3.0 |
| sample_dog_bordercollie_01.jpg | 狗 / 边境牧羊犬 | Pilleybianchi | https://commons.wikimedia.org/wiki/File:Chaser_the_BC,_snow_full_body.jpg | https://upload.wikimedia.org/wikipedia/commons/9/97/Chaser_the_BC%2C_snow_full_body.jpg | CC BY-SA 4.0 |
| sample_dog_husky_01.jpg（纠错替换） | 狗 / 哈士奇 | localpups | https://commons.wikimedia.org/wiki/File:3218-siberian-husky-dog_(19881570453).jpg | https://upload.wikimedia.org/wikipedia/commons/9/99/3218-siberian-husky-dog_%2819881570453%29.jpg | CC BY 2.0 |
| sample_dog_shiba_01.jpg | 狗 / 柴犬 | Canarian | https://commons.wikimedia.org/wiki/File:Shiba_Inu_red.jpg | https://upload.wikimedia.org/wikipedia/commons/7/77/Shiba_Inu_red.jpg | CC BY-SA 4.0 |
| sample_dog_dalmatian_01.jpg | 狗 / 大麦町（斑点） | Acabashi | https://commons.wikimedia.org/wiki/File:Dalmatian_at_Easton_Lodge_Gardens_open_day,_Little_Easton,_Essex,_England_02.jpg | https://upload.wikimedia.org/wikipedia/commons/b/bb/Dalmatian_at_Easton_Lodge_Gardens_open_day%2C_Little_Easton%2C_Essex%2C_England_02.jpg | CC BY-SA 4.0 |
| sample_sparrow_01.jpg | 其他 / 麻雀 | Aaron Lucas | https://commons.wikimedia.org/wiki/File:Female_house_sparrow_at_bird_bath_3.jpg | https://upload.wikimedia.org/wikipedia/commons/9/97/Female_house_sparrow_at_bird_bath_3.jpg | CC BY 4.0 |
| sample_pigeon_01.jpg | 其他 / 鸽子 | Muhammad Mahdi Karim | https://commons.wikimedia.org/wiki/File:Feral_Pigeon_Columba_livia,_Bangalore,_Karnataka,_India.jpg | https://upload.wikimedia.org/wikipedia/commons/e/eb/Feral_Pigeon_Columba_livia%2C_Bangalore%2C_Karnataka%2C_India.jpg | GFDL 1.2 |
| sample_turtle_01.jpg（纠错替换） | 其他 / 乌龟 | Parth.2211 | https://commons.wikimedia.org/wiki/File:Basking_turtle.jpg | https://upload.wikimedia.org/wikipedia/commons/0/0d/Basking_turtle.jpg | CC BY-SA 4.0 |
| sample_rabbit_01.jpg | 其他 / 兔子 | Friedrich Haag | https://commons.wikimedia.org/wiki/File:Heimtier_004_2023_08_26.jpg | https://upload.wikimedia.org/wikipedia/commons/3/31/Heimtier_004_2023_08_26.jpg | CC BY-SA 4.0 |
| sample_goldfish_01.jpg（纠错替换） | 其他 / 金鱼 | Kolforn | https://commons.wikimedia.org/wiki/File:2018-05-13_Goldfish,_Cromer,_Norfolk_(2).JPG | https://upload.wikimedia.org/wikipedia/commons/1/14/2018-05-13_Goldfish%2C_Cromer%2C_Norfolk_%282%29.JPG | CC BY-SA 4.0 |
| sample_koi_01.jpg（纠错替换） | 其他 / 鲤鱼（锦鲤） | JanRehschuh | https://commons.wikimedia.org/wiki/File:Koi_2010-08-29_Pond_Teich_IMG_9122.JPG | https://upload.wikimedia.org/wikipedia/commons/f/fa/Koi_2010-08-29_Pond_Teich_IMG_9122.JPG | CC BY-SA 3.0 |
| sample_frog_01.jpg（纠错替换） | 其他 / 青蛙 | Ryan Hodnett | https://commons.wikimedia.org/wiki/File:Green_Frog_(Lithobates_clamitans)_-_Guelph,_Ontario_03.jpg | https://upload.wikimedia.org/wikipedia/commons/6/6e/Green_Frog_%28Lithobates_clamitans%29_-_Guelph%2C_Ontario_03.jpg | CC BY-SA 4.0 |
| sample_duck_01.jpg | 其他 / 鸭子 | Qwertyxp2000 | https://commons.wikimedia.org/wiki/File:Female_mallard_duck_on_grass_in_Hamilton_Gardens.jpg | https://upload.wikimedia.org/wikipedia/commons/8/82/Female_mallard_duck_on_grass_in_Hamilton_Gardens.jpg | CC BY 4.0 |

纠错记录：第一轮中 sample_cat_black_01.jpg 与 sample_cat_white_01.jpg 曾误下为同一张人物照片（王室家庭照，两文件 sha256 相同），已分别替换为真正的纯黑猫（File:Black cat lying on a blue bed quilt.jpg，CC BY 4.0）与纯白猫（File:White cat on concrete stairs - 01.jpg，CC BY 4.0）；sample_cat_siamese_01.jpg 曾误下为石像，已替换为巧克力重点色暹罗猫侧面站立照（File:Siamese cat, chocolate point.jpg，CC BY-SA 4.0）；sample_koi_01.jpg 曾为鱼群俯拍，已替换为单只橙色锦鲤水中侧面游姿照（File:Koi 2010-08-29 Pond Teich IMG 9122.JPG，CC BY-SA 3.0）；三花、青蛙、金鱼、乌龟四张亦经目检发现不符（人物/文物/插图/多只混杂）一并替换；哈士奇原缺失，已补齐（File:3218-siberian-husky-dog (19881570453).jpg，CC BY 2.0）。
