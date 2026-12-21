
import React, { useMemo, useState } from "react";
import { createRoot } from "react-dom/client";
import { createClient } from "@supabase/supabase-js";
import {
  Home, PlusCircle, ClipboardList, UserRound, Search,
  ShieldCheck, Menu, X, Upload, LogIn, LogOut,
  Package, ChevronRight, Info, Filter
} from "lucide-react";
import "./style.css";

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL;
const supabaseKey = import.meta.env.VITE_SUPABASE_ANON_KEY;
const supabase = supabaseUrl && supabaseKey
  ? createClient(supabaseUrl, supabaseKey)
  : null;

const demoProducts = [
  {
    id: "CG-SP-000101",
    game: "Võ Lâm Truyền Kỳ",
    price: 2500000,
    desc: "Tài khoản game, thông tin rõ ràng.",
    status: "approved",
    image: "https://images.unsplash.com/photo-1511512578047-dfb367046420?w=900"
  },
  {
    id: "CG-SP-000102",
    game: "MU Online",
    price: 1800000,
    desc: "Tài khoản MU Online.",
    status: "approved",
    image: "https://images.unsplash.com/photo-1542751371-adc38448a05e?w=900"
  },
  {
    id: "CG-SP-000103",
    game: "Tam Quốc",
    price: 3200000,
    desc: "Tài khoản game Tam Quốc.",
    status: "approved",
    image: "https://images.unsplash.com/photo-1535223289827-42f1e9919769?w=900"
  },
  {
    id: "CG-SP-000104",
    game: "Kiếm Thế",
    price: 950000,
    desc: "Tài khoản Kiếm Thế.",
    status: "approved",
    image: "https://images.unsplash.com/photo-1493711662062-fa541adb3fc8?w=900"
  }
];

const money = n =>
  new Intl.NumberFormat("vi-VN").format(Number(n) || 0) + " đ";

function App() {
  const [tab, setTab] = useState("home");
  const [search, setSearch] = useState("");
  const [gameFilter, setGameFilter] = useState("Tất cả");
  const [products, setProducts] = useState(demoProducts);
  const [orders, setOrders] = useState([]);
  const [user, setUser] = useState(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [showPolicy, setShowPolicy] = useState(false);
  const [agreed, setAgreed] = useState(false);

  const [form, setForm] = useState({
    game: "",
    description: "",
    price: "",
    images: []
  });

  const [profile, setProfile] = useState({
    full_name: "",
    phone: "",
    zalo: "",
    bank_name: "",
    bank_account: "",
    bank_holder: ""
  });

  const [mobileMenu, setMobileMenu] = useState(false);

  const games = [
    "Tất cả",
    ...new Set(products.map(p => p.game))
  ];

  const visible = useMemo(
    () =>
      products.filter(
        p =>
          p.status === "approved" &&
          (gameFilter === "Tất cả" || p.game === gameFilter) &&
          [p.game_name || p.game, p.product_code || p.id, p.description || p.desc]
            .join(" ")
            .toLowerCase()
            .includes(search.toLowerCase())
      ),
    [products, search, gameFilter]
  );

  async function signIn() {
    if (!supabase) {
      setNotice("Chưa cấu hình Supabase. Vui lòng xem README.");
      return;
    }

    const { error } = await supabase.auth.signInWithOAuth({
      provider: "google",
      options: { redirectTo: window.location.origin }
    });

    if (error) setNotice(error.message);
  }

  async function signOut() {
    if (supabase) await supabase.auth.signOut();
    setUser(null);
    setNotice("Đã đăng xuất.");
  }

  React.useEffect(() => {
    if (!supabase) return;

    supabase.auth.getSession().then(({ data }) => {
      setUser(data.session?.user || null);
    });

    const {
      data: { subscription }
    } = supabase.auth.onAuthStateChange((_event, session) => {
      setUser(session?.user || null);
    });

    return () => subscription.unsubscribe();
  }, []);

  async function loadProducts() {
    if (!supabase) return;

    const { data, error } = await supabase
      .from("products")
      .select("*")
      .eq("status", "approved")
      .order("created_at", { ascending: false });

    if (!error && data) {
      setProducts(
        data.map(p => ({
          ...p,
          game: p.game_name,
          price: p.price,
          image: p.image_urls?.[0] || demoProducts[0].image
        }))
      );
    }
  }

  React.useEffect(() => {
    loadProducts();
  }, []);

  function update(key, value) {
    setForm(old => ({ ...old, [key]: value }));
  }

  async function submitListing(event) {
    event.preventDefault();

    if (!user) {
      setNotice("Đăng nhập Google trước khi gửi sản phẩm.");
      return;
    }

    if (form.images.length < 5) {
      setNotice("Vui lòng chọn ít nhất 5 ảnh, tối đa 10 ảnh.");
      return;
    }

    setShowPolicy(true);
  }

  async function confirmListing() {
    if (!agreed) {
      setNotice("Vui lòng đồng ý chính sách trước khi gửi.");
      return;
    }

    setBusy(true);

    const productCode = "CG-SP-" + String(Date.now()).slice(-6);

    const payload = {
      product_code: productCode,
      user_id: user.id,
      game_name: form.game,
      description: form.description,
      price: Number(form.price),
      status: "pending"
    };

    if (!supabase) {
      setNotice("Chưa cấu hình Supabase. Chưa thể gửi sản phẩm thật.");
      setBusy(false);
      return;
    }

    const paths = [];

    for (const file of form.images) {
      const path =
        `${user.id}/${Date.now()}-${file.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;

      const { error } = await supabase.storage
        .from("product-images")
        .upload(path, file, { upsert: false });

      if (error) {
        setNotice("Tải ảnh lỗi: " + error.message);
        setBusy(false);
        return;
      }

      paths.push(path);
    }

    const { error } = await supabase
      .from("products")
      .insert({ ...payload, image_paths: paths });

    if (error) {
      setNotice("Gửi sản phẩm lỗi: " + error.message);
      setBusy(false);
      return;
    }

    setNotice(`Đã gửi ${productCode}. Sản phẩm đang chờ duyệt.`);
    setShowPolicy(false);
    setForm({ game: "", description: "", price: "", images: [] });
    setAgreed(false);
    setBusy(false);
    setTab("orders");
  }

  async function createOrder(product) {
    if (!user) {
      setNotice("Đăng nhập trước khi đặt mua.");
      return;
    }

    const code = "CG-MDH-" + String(Date.now()).slice(-6);

    if (supabase) {
      const { error } = await supabase.from("orders").insert({
        order_code: code,
        product_id: product.id,
        buyer_id: user.id,
        amount: product.price,
        status: "awaiting_payment"
      });

      if (error) {
        setNotice(error.message);
        return;
      }
    }

    setOrders(old => [
      {
        code,
        product,
        status: "Chờ thanh toán"
      },
      ...old
    ]);

    setNotice(
      `Đã tạo đơn ${code}. Sàn sẽ xử lý sau khi xác nhận thanh toán.`
    );

    setTab("orders");
  }

  const nav = [
    ["home", "Trang chủ", Home],
    ["sell", "Đăng bán", PlusCircle],
    ["orders", "Đơn hàng", ClipboardList],
    ["account", "Tài khoản", UserRound]
  ];

  return (
    <div className="app">
      <header className="topbar">
        <button className="brand" onClick={() => setTab("home")}>
          <span className="horse">♞</span>
          <span>
            CHỢ<span className="gold">GAME</span>
            <small>CHỢ GIAO DỊCH GAME</small>
          </span>
        </button>

        <div className="desktop-nav">
          {nav.map(([id, label, Icon]) => (
            <button
              key={id}
              className={tab === id ? "active" : ""}
              onClick={() => setTab(id)}
            >
              <Icon size={17} />
              {label}
            </button>
          ))}
        </div>

        <div className="top-actions">
          {user ? (
            <button className="user-pill" onClick={() => setTab("account")}>
              {user.email}
            </button>
          ) : (
            <button className="login" onClick={signIn}>
              <LogIn size={16} /> Đăng nhập
            </button>
          )}

          <button
            className="hamb"
            onClick={() => setMobileMenu(!mobileMenu)}
          >
            <Menu />
          </button>
        </div>
      </header>

      {mobileMenu && (
        <div className="mobile-menu">
          {nav.map(([id, label, Icon]) => (
            <button
              key={id}
              onClick={() => {
                setTab(id);
                setMobileMenu(false);
              }}
            >
              <Icon size={18} /> {label}
            </button>
          ))}
        </div>
      )}

      {notice && (
        <div className="notice">
          <Info size={17} />
          {notice}
          <button onClick={() => setNotice("")}>
            <X size={16} />
          </button>
        </div>
      )}

      <main>
        {tab === "home" && (
          <>
            <section className="hero">
              <div>
                <div className="eyebrow">SÀN GIAO DỊCH TÀI KHOẢN GAME</div>
                <h1>
                  SĂN ACC CHẤT.
                  <br />
                  <span>GIAO DỊCH AN TÂM.</span>
                </h1>
                <p>
                  Tìm kiếm tài khoản game phù hợp. Thông tin sản phẩm được
                  kiểm duyệt trước khi hiển thị.
                </p>
                <button
                  className="primary"
                  onClick={() =>
                    document
                      .getElementById("market")
                      ?.scrollIntoView({ behavior: "smooth" })
                  }
                >
                  Khám phá tài khoản <ChevronRight size={18} />
                </button>
              </div>
              <div className="hero-mark">
                ♞<span>CHỢGAME</span>
              </div>
            </section>

            <section id="market" className="market">
              <div className="section-head">
                <div>
                  <div className="eyebrow">CHỢ TÀI KHOẢN</div>
                  <h2>Tài khoản đang bán</h2>
                </div>
                <span className="muted">{visible.length} sản phẩm</span>
              </div>

              <div className="filters">
                <div className="search">
                  <Search size={18} />
                  <input
                    placeholder="Tìm tên game hoặc mã sản phẩm..."
                    value={search}
                    onChange={e => setSearch(e.target.value)}
                  />
                </div>

                <div className="filter-select">
                  <Filter size={17} />
                  <select
                    value={gameFilter}
                    onChange={e => setGameFilter(e.target.value)}
                  >
                    {games.map(game => (
                      <option key={game}>{game}</option>
                    ))}
                  </select>
                </div>
              </div>

              <div className="product-grid">
                {visible.map(product => (
                  <article className="product" key={product.id}>
                    <div className="product-img">
                      <img src={product.image || demoProducts[0].image} />
                      <span className="verified">
                        <ShieldCheck size={14} /> Đã duyệt
                      </span>
                    </div>

                    <div className="product-body">
                      <div className="product-code">
                        {product.product_code || product.id}
                      </div>
                      <h3>{product.game_name || product.game}</h3>
                      <p className="desc">
                        {product.description || product.desc}
                      </p>

                      <div className="product-foot">
                        <strong>{money(product.price)}</strong>
                        <button onClick={() => createOrder(product)}>
                          Mua ngay
                        </button>
                      </div>
                    </div>
                  </article>
                ))}
              </div>

              {visible.length === 0 && (
                <div className="empty">
                  Không tìm thấy sản phẩm phù hợp.
                </div>
              )}
            </section>
          </>
        )}

        {tab === "sell" && (
          <section className="form-wrap">
            <div className="section-head">
              <div>
                <div className="eyebrow">DÀNH CHO NGƯỜI BÁN</div>
                <h2>Đăng bán tài khoản</h2>
                <p className="muted">
                  Sản phẩm sẽ được quản trị viên kiểm duyệt trước khi công khai.
                </p>
              </div>
            </div>

            {!user && (
              <div className="callout">
                Đăng nhập Google để gửi sản phẩm.
                <button onClick={signIn}>Đăng nhập</button>
              </div>
            )}

            <form className="listing-form" onSubmit={submitListing}>
              <label>
                Tên game cụ thể *
                <input
                  required
                  value={form.game}
                  onChange={e => update("game", e.target.value)}
                  placeholder="Ví dụ: Võ Lâm Truyền Kỳ 1"
                />
              </label>

              <label>
                Giá bán (VNĐ) *
                <input
                  required
                  type="number"
                  min="1000"
                  value={form.price}
                  onChange={e => update("price", e.target.value)}
                  placeholder="Nhập giá"
                />
              </label>

              <label>
                Mô tả sản phẩm *
                <textarea
                  required
                  value={form.description}
                  onChange={e => update("description", e.target.value)}
                  placeholder="Mô tả trung thực tình trạng tài khoản."
                />
              </label>

              <label className="upload">
                <Upload size={20} />
                Ảnh sản phẩm (5–10 ảnh)
                <input
                  type="file"
                  accept="image/*"
                  multiple
                  onChange={e =>
                    update("images", Array.from(e.target.files || []).slice(0, 10))
                  }
                />
                <small>{form.images.length} ảnh đã chọn</small>
              </label>

              <div className="callout">
                <ShieldCheck size={19} />
                Không đưa mật khẩu, OTP, số điện thoại hoặc Zalo vào ảnh/mô tả công khai.
              </div>

              <button className="primary full" type="submit">
                Chốt đăng bán <ChevronRight size={18} />
              </button>
            </form>
          </section>
        )}

        {tab === "orders" && (
          <section className="form-wrap">
            <div className="eyebrow">THEO DÕI GIAO DỊCH</div>
            <h2>Đơn hàng</h2>

            {orders.length ? (
              orders.map(order => (
                <div className="order" key={order.code}>
                  <Package />
                  <div>
                    <b>{order.code}</b>
                    <p>{order.product.game} · {money(order.product.price)}</p>
                    <small>{order.status}</small>
                  </div>
                  <span className="pending">Chờ thanh toán</span>
                </div>
              ))
            ) : (
              <div className="empty">
                <ClipboardList size={32} />
                <h3>Chưa có đơn hàng</h3>
                <p>Các giao dịch mua bán của bạn sẽ hiển thị tại đây.</p>
                <button className="primary" onClick={() => setTab("home")}>
                  Xem tài khoản
                </button>
              </div>
            )}
          </section>
        )}

        {tab === "account" && (
          <section className="form-wrap">
            <div className="eyebrow">THÔNG TIN CÁ NHÂN</div>
            <h2>Tài khoản</h2>

            {user ? (
              <>
                <div className="profile">
                  <div className="avatar">
                    {(user.email || "U")[0].toUpperCase()}
                  </div>
                  <div>
                    <b>{user.user_metadata?.full_name || "Thành viên CHỢGAME"}</b>
                    <p>{user.email}</p>
                    <small>Đăng nhập Google</small>
                  </div>
                </div>

                <h3>Thông tin liên hệ & nhận tiền</h3>

                <div className="listing-form">
                  <label>
                    Họ và tên
                    <input
                      value={profile.full_name}
                      onChange={e =>
                        setProfile({ ...profile, full_name: e.target.value })
                      }
                    />
                  </label>

                  <div className="two">
                    <label>
                      Số điện thoại
                      <input
                        value={profile.phone}
                        onChange={e =>
                          setProfile({ ...profile, phone: e.target.value })
                        }
                      />
                    </label>

                    <label>
                      Zalo
                      <input
                        value={profile.zalo}
                        onChange={e =>
                          setProfile({ ...profile, zalo: e.target.value })
                        }
                      />
                    </label>
                  </div>

                  <label>
                    Ngân hàng
                    <input
                      value={profile.bank_name}
                      onChange={e =>
                        setProfile({ ...profile, bank_name: e.target.value })
                      }
                    />
                  </label>

                  <div className="two">
                    <label>
                      Số tài khoản
                      <input
                        value={profile.bank_account}
                        onChange={e =>
                          setProfile({ ...profile, bank_account: e.target.value })
                        }
                      />
                    </label>

                    <label>
                      Chủ tài khoản
                      <input
                        value={profile.bank_holder}
                        onChange={e =>
                          setProfile({ ...profile, bank_holder: e.target.value })
                        }
                      />
                    </label>
                  </div>

                  <button
                    className="primary"
                    onClick={() =>
                      setNotice("Cần cấu hình bảng hồ sơ Supabase để lưu thông tin thật.")
                    }
                  >
                    Lưu thông tin
                  </button>
                </div>

                <button className="logout" onClick={signOut}>
                  <LogOut size={17} /> Đăng xuất
                </button>
              </>
            ) : (
              <div className="empty">
                <UserRound size={32} />
                <h3>Đăng nhập để quản lý tài khoản</h3>
                <button className="primary" onClick={signIn}>
                  Tiếp tục với Google
                </button>
              </div>
            )}
          </section>
        )}
      </main>

      <footer>
        <div className="footer-brand">
          ♞ CHỢ<span className="gold">GAME</span>
        </div>
        <p>Chợ giao dịch tài khoản game · Giao dịch minh bạch, thông tin rõ ràng.</p>
        <small>© 2026 CHỢGAME. Bản phát triển ban đầu.</small>
      </footer>

      <nav className="bottom-nav">
        {nav.map(([id, label, Icon]) => (
          <button
            key={id}
            className={tab === id ? "active" : ""}
            onClick={() => setTab(id)}
          >
            <Icon size={20} />
            <span>{label}</span>
          </button>
        ))}
      </nav>

      {showPolicy && (
        <div className="modal-back">
          <div className="modal">
            <button className="modal-x" onClick={() => setShowPolicy(false)}>
              <X />
            </button>

            <div className="eyebrow">ĐỌC TRƯỚC KHI GỬI</div>
            <h2>Chính sách đăng bán</h2>

            <div className="policy-text">
              <p>1. Người bán cam kết có quyền chuyển nhượng tài khoản và cung cấp thông tin chính xác.</p>
              <p>2. Không đăng mật khẩu, OTP, thông tin liên hệ hoặc dữ liệu riêng tư trong nội dung công khai.</p>
              <p>3. Người bán phối hợp với người mua và quản trị viên để bàn giao tài khoản.</p>
              <p>4. CHỢGAME dự kiến thu phí 5% trên giao dịch thành công; mức phí phải được công bố trước khi áp dụng.</p>
              <p>5. Tranh chấp được quản trị viên xem xét theo bằng chứng và chính sách hoàn tiền đã công bố.</p>
              <p>6. Việc chuyển nhượng phải tuân thủ điều khoản của nhà phát hành game.</p>
            </div>

            <label className="agree">
              <input
                type="checkbox"
                checked={agreed}
                onChange={e => setAgreed(e.target.checked)}
              />
              Tôi đã đọc và đồng ý chính sách đăng bán.
            </label>

            <button
              className="primary full"
              disabled={!agreed || busy}
              onClick={confirmListing}
            >
              {busy ? "Đang gửi..." : "Xác nhận gửi kiểm duyệt"}
            </button>
          </div>
        </div>
      )}
    </div>
  );
}

createRoot(document.getElementById("root")).render(<App />);
