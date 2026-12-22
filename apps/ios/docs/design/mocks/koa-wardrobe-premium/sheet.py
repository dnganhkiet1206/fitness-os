from ksvg import *
d=load('new.swift.txt'); N=d['nodes']; V=dict(vb='0 0 240 312',cw=240,ch=312)
OUT=[('Nền tảng|Nón đội ngược · Áo thun · Quần short · Giày tập',['head_p_snap','top_p_tee','bottom_p_short','shoes_p_trainer'],'content'),
('Sức mạnh|Băng thấm mồ hôi · Stringer · Quần squat · Giày cử tạ',['head_p_sweat','top_p_stringer','bottom_p_squat','shoes_p_lifter','hand_p_wrap'],'grin'),
('Đường chạy|Nón chạy · Singlet · Quần chạy · Giày đua',['head_p_runcap','top_p_singlet','bottom_p_split','shoes_p_racer'],'happy'),
('Hồi phục|Tai nghe · Hoodie dày · Jogger · Dép và tất',['head_p_phones','top_p_hoodie','bottom_p_jogger','shoes_p_slide'],'content'),
('Theo mùa: Mùa đông|Nón len tập · Áo giữ nhiệt kéo khoá · Quần chạy lạnh · Giày trail',['head_p_beanie','top_p_halfzip','bottom_p_tights','shoes_p_trail'],'happy'),
('Theo mùa: Tết|Băng đô mai · Áo tập đỏ viền vàng · Quần sọc · Giày Tết',['head_p_tetband','top_p_tet','bottom_p_tetshort','shoes_p_tetshoe'],'grin')]
grid(N,OUT,3,'mock_6_bo',scale=2.3,**V)
BA=[('Đang bán|',['head_cap','top_tee','bottom_short','shoes_sneaker'],'content'),('Đang bán|',['head_band','top_tank','bottom_short','shoes_sneaker'],'content'),
('Đang bán|',['head_phones','top_hoodie','bottom_jogger','shoes_runner'],'content'),('Đang bán|',['head_band','top_tank','bottom_jogger','shoes_runner','back_hydro'],'content'),
('Bản mới|',OUT[0][1],'content'),('Bản mới|',OUT[1][1],'content'),('Bản mới|',OUT[3][1],'content'),('Bản mới|',OUT[2][1]+['back_p_vest'],'content')]
grid(N,BA,4,'mock_truoc_sau',scale=1.9,**V)
EX=[('Áo khoác nước|hai bình mềm trước ngực',['head_p_runcap','top_p_singlet','bottom_p_split','shoes_p_racer','back_p_vest'],'content'),
('Bình thép|Koa uống lúc nghỉ giữa set',['head_p_snap','top_p_tee','bottom_p_short','shoes_p_trainer','hand_p_bottle'],'happy'),
('Băng quấn cổ tay|đeo thật trên tay, không phải cầm',['head_p_sweat','top_p_stringer','bottom_p_squat','shoes_p_lifter','hand_p_wrap'],'content'),
('Phối chéo|',['head_p_snap','top_p_hoodie','bottom_p_squat','shoes_p_trainer'],'happy'),
('Phối chéo|',['head_p_beanie','top_p_tee','bottom_p_jogger','shoes_p_lifter'],'content'),
('Phối chéo|',['head_p_phones','top_p_stringer','bottom_p_short','shoes_p_slide','hand_p_wrap'],'grin')]
grid(N,EX,3,'mock_phoi_cheo',scale=2.1,**V)
