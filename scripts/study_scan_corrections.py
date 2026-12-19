"""Transcriptions checked against the printed artwork.

Entries use the source SHA-256 prefix, PDF page numbers and top-left boxes on a 320-high proof. Text
follows the illustration in reading order. An optional angle follows a
diagonal/vertical baseline. Ordinary prose uses the engine's word boxes.
"""

ARTWORK = {
    ("370844c08a7ac071", 1): "19 247 210 26 What Makes a Hero?",
    ("ebde0896df6581ec", 4): """83 20 86 11 Find the Trumpets
34 34 183 8 Find and color the six trumpets that are hidden in the picture below.""",
    ("567eb3ebd47201b7", 12): """83 14 82 11 Let's Remember
17 27 208 8 Color the spaces that have dots. You'll find the subject of today's lesson.""",
    ("e11f112eaf985335", 16): """72 15 104 12 Where Are the Lions?
53 32 132 10 Find the four lions hidden in the picture below.""",
    ("a0e042410ada131e", 12): """83 19 82 11 Someone Special
19 33 207 7 Color the spaces that have dots inside. You will see what David and Jonathan
19 40 17 6 were.""",
}

# Memory verse visual aids in the Primary Pals teacher guides.
GUIDES = {
    "fbaf069ab33065c7": {
        6: """103 72 117 12 Thou shalt call his name
60 119 131 46 JESUS
47 184 97 13 For he shall save his
47 198 100 13 people from their sins.
100 216 46 9 Matthew 1:21""",
        10: """32 43 112 12 She brought forth her
32 57 69 12 firstborn son,
22 104 190 13 and wrapped him in swaddling clothes,
41 145 161 14 and laid him in a manger,
61 170 117 10 because there was no
61 180 117 10 room for them in the
61 190 19 10 inn.
131 189 47 11 Luke 2:7""",
        14: """91 45 47 14 Fear not:
76 117 73 14 for, behold, I
96 131 31 14 bring
102 146 20 13 you
68 196 87 22 good tidings of great
108 222 19 12 joy
52 234 147 15 which shall be to all people.
127 249 45 13 Luke 2:10""",
        18: """101 63 38 14 When
82 79 82 15 they saw the
104 95 33 15 star,
29 228 26 15 they
53 257 35 12 rejoiced
87 278 70 12 with exceeding
160 256 29 16 great
191 232 18 14 joy.
189 245 30 10 Matt. 2:10""",
        22: """88 179 33 14 Arise,
148 113 20 13 and
153 128 25 13 take
160 141 19 13 the
154 155 29 15 young
154 170 24 13 child
60 89 79 13 and his mother,
30 146 19 13 and
32 161 22 14 flee
88 213 63 15 into Egypt.
157 213 58 13 Matthew 2:13""",
    },
    "99978deb7454fd2f": {
        6: """71 64 106 16 And Jesus increased
72 94 108 15 in wisdom and stature
71 122 94 15 and in favor with
71 154 79 16 God and man.
125 168 54 13 Luke 2:52""",
        10: """63 62 75 16 Behold the
52 79 98 17 Lamb of God,
51 137 131 18 which taketh away the
60 217 112 16 sin of the world.
73 234 56 16 John 1:29""",
        14: """61 31 133 19 For it is written,
61 84 124 20 Thou shalt worship
62 104 123 20 the Lord thy God,
21 256 211 19 and him only shalt thou serve.
146 275 85 14 Matthew 4:10""",
        18: """88 81 73 20 Follow me,
63 124 111 21 and I will make
90 160 88 20 you fishers
159 191 52 13 @-57 of men.
45 244 63 13 @55 Matthew 4:19""",
    },
    "f6ef4fbfd80d2a56": {
        6: """25 262 245 14 @61 The Lord is my shepherd.
142 70 61 13 @54 Psalm 23:1""",
        10: """61 88 123 16 Thy word have I
62 111 120 16 hid in mine heart
71 134 103 17 that I might not
89 157 65 17 sin against
106 180 30 14 thee.
88 202 67 11 Psalm 119:11""",
        14: """29 131 30 15 Thou
60 107 29 17 shalt
63 73 25 16 love
155 74 23 18 thy
172 129 47 14 @-43 neighbor
78 145 13 14 as
138 139 34 16 thyself.
100 156 42 20 Matthew 22:39""",
        18: """38 53 34 10 Watch
37 64 36 11 therefore,
75 152 98 29 for ye know neither the day
179 135 42 10 @43 nor the hour
30 184 143 11 wherein the Son of man cometh.
181 185 46 10 Matthew 25:13""",
    },
    "5e0c556c3c028cea": {
        6: """73 227 89 13 My God shall supply
38 113 35 14 all your
45 127 27 12 need
91 77 45 13 according
83 90 31 11 to his
95 102 30 11 riches
125 134 58 12 in glory by
120 146 66 12 Christ Jesus.""",
        10: """93 50 53 15 Hosanna:
70 165 102 17 Blessed is the King
94 182 49 14 of Israel
46 222 157 15 that cometh in the name of the
73 239 29 14 Lord.
129 239 50 14 John 12:13""",
        14: """68 98 115 16 If ye know these things,
86 157 27 14 happy
92 172 15 11 are
92 185 14 12 ye
134 157 26 14 if ye
141 172 12 11 do
134 185 25 11 them.
93 216 60 13 John 13:17""",
        18: """114 47 23 12 Then
113 63 22 13 said
110 75 30 15 Jesus,
62 102 129 16 Father, forgive them;
115 130 20 13 for
113 145 23 11 they
112 157 25 12 know
116 170 17 12 not
114 182 23 12 what
113 195 23 13 they
118 208 16 12 do.
90 239 61 12 Luke 23:34""",
        22: """83 95 114 14 Now is Christ risen
113 146 81 15 from the dead.
22 212 80 12 1 Corinthians 15:20""",
    },
    "f76bacda51ea1654": {
        6: """88 160 26 12 @90 God
105 170 43 12 @90 gave them
122 166 48 12 @90 knowledge
140 159 19 12 @90 and
156 161 23 12 @90 skill
140 273 49 12 @90 in all
157 273 40 12 @90 learning
139 55 23 12 @90 and
157 67 42 12 @90 wisdom.
192 180 55 10 @90 Daniel 1:17""",
        10: """71 268 119 15 He shall call upon me,
122 113 99 10 @54 and I will answer him:
154 170 136 10 @69 I will be with him in trouble,
200 192 155 10 @86 I will deliver him and honour him.
190 24 32 14 Psalms 91:15""",
        14: """86 70 81 16 Our God whom
100 85 50 13 we serve
79 120 98 14 is able to deliver us
103 169 48 13 from the
91 183 69 14 burning fiery
109 197 37 12 furnace.
99 223 56 14 Daniel 3:17""",
        18: """87 144 52 14 My God
85 158 55 13 hath sent
86 170 59 15 his angel,
124 201 24 13 and
122 215 29 13 hath
122 229 28 13 shut
108 242 58 13 the lions'
121 256 48 14 mouths.""",
    },
    "d94d65d4aa57df8a": {
        6: """99 195 45 12 @39 Children,
74 158 21 13 @47 obey
95 136 54 14 your parents
162 176 11 11 in
151 197 38 13 @55 the Lord,
79 212 39 13 @-25 for this is
71 183 24 10 @-68 right.
177 93 52 9 @86 Ephesians 6:1""",
        10: """35 101 18 11 His
33 113 33 11 mother
35 126 24 11 saith
33 138 22 11 unto
34 150 16 12 the
34 162 41 12 servants,
106 72 76 12 Whatsoever He
103 84 76 13 saith unto you,
159 157 14 13 do
158 171 14 11 it.
146 187 41 11 John 2:5""",
        14: """79 223 63 14 @71 For this child
80 166 43 14 I prayed;
68 127 48 12 @90 and the
85 126 29 13 @90 Lord
188 238 114 10 @90 hath given me my
188 129 46 10 @90 petition.
188 81 57 10 @90 1 Samuel 1:27""",
        18: """71 163 81 13 @90 By faith Moses,
119 219 110 13 @90 when he was born,
171 242 186 10 @90 was hid three months of his parents.
182 116 55 10 @90 Hebrews 11:23""",
    },
    "bd545adea4ed742e": {
        6: """96 88 59 15 With God
99 165 64 14 all things
92 182 77 14 are possible.
146 220 51 11 @-79 Matthew 19:26""",
        10: """107 65 49 15 The God
87 142 78 14 that answereth
104 159 43 15 by fire,
71 221 116 15 let him be God.
131 246 46 10 1 Kings 18:24""",
        14: """81 55 29 16 Let a
75 74 32 15 double
70 91 37 15 portion
141 55 19 15 of
141 74 21 14 thy
136 91 31 14 spirit
44 207 68 15 be upon me.
140 207 54 14 2 Kings 2:9""",
        18: """82 103 22 14 And
78 120 25 15 they
69 138 43 15 were all
62 155 43 16 amazed
139 87 27 15 at the
133 104 39 15 mighty
134 121 40 15 power
140 139 38 15 of God.
126 185 57 15 Luke 9:43""",
        21: """47 125 33 14 The
49 142 27 14 angel
45 160 40 14 of the
53 176 28 14 Lord
76 65 56 14 @24 encampeth
139 49 35 15 round
180 66 33 16 @-45 about
210 102 22 13 @-65 them
219 142 24 12 @-86 that
209 178 30 12 @-122 fear
185 204 25 13 @-148 him,
126 76 19 14 and
117 91 53 16 delivereth
111 108 26 15 them.
103 168 28 21 Psalm 34:7""",
    },
    "0ba44aa93643804a": {
        6: """108 78 35 13 For the
117 96 18 12 Son
111 113 31 13 of Man
59 139 133 13 is come to seek and to save
51 215 87 13 that which is lost.
161 215 41 13 Luke 19:10""",
        10: """79 78 20 13 And
83 95 15 13 he
78 112 29 14 arose,
160 53 18 12 and
168 70 36 13 rebuked
181 87 15 13 the
190 103 23 13 wind,
157 146 41 13 and said
144 163 65 13 unto the sea,
73 213 70 13 Peace, be still.
174 213 50 13 Mark 4:39""",
        14: """105 140 29 15 Arise,
97 192 78 15 take up thy bed
182 142 18 13 and
179 158 24 14 walk.
173 219 41 13 Mark 2:9""",
        18: """51 95 18 14 And
39 111 32 15 Jesus
46 132 26 14 came
88 89 21 12 and
94 98 35 11 spake
107 106 40 12 unto them
113 116 31 11 saying,
98 63 67 14 All power is
130 80 53 13 given unto
159 99 18 11 me,
141 140 54 13 in heaven
126 155 76 14 and in earth.
162 181 49 14 Mark 2:9""",
    },
    "1f18d21d798a72c1": {
        6: """96 95 76 15 But ye shall
101 112 64 15 receive power
81 228 39 20 after that the
152 224 33 21 Holy Ghost
57 266 98 12 is come upon you.
179 265 37 13 Acts 1:8""",
        10: """115 91 116 14 In the name of Jesus
200 105 35 13 Christ
159 166 43 22 of Nazareth
56 236 92 14 rise up and walk.
172 236 40 14 Acts 3:6""",
        14: """61 99 35 15 Go ye
163 93 27 14 into
156 110 35 14 all the
161 126 28 14 world,
81 177 93 15 and preach the
64 193 116 15 Gospel to every
113 211 47 14 creature.
144 235 46 11 @-77 Mark 16:15""",
        17: """60 74 37 16 Jesus
60 91 38 15 Christ
166 89 37 16 maketh
172 108 25 14 thee
68 232 36 16 whole.
151 232 51 15 Acts 9:34""",
    },
}
for guide, pages in GUIDES.items():
    ARTWORK.update({(guide, n): rows for n, rows in pages.items()})
