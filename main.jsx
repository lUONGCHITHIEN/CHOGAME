import React, { useMemo, useState, useEffect, useCallback } from "react";
import { createRoot } from "react-dom/client";
import { createClient } from "@supabase/supabase-js";
import {
  Home, PlusCircle, ClipboardList, UserRound, Search,
  ShieldCheck, Menu, X, Upload, LogIn, LogOut,
  Package, ChevronRight, Info, Filter, Wallet, Store, RefreshCw, Eye, Pencil
} from "lucide-react";
import "./style.css";

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL;
const supabaseKey =
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
  import.meta.env.VITE_SUPABASE_ANON_KEY;

const supabase =
  supabaseUrl && supabaseKey
    ? createClient(supabaseUrl, supabaseKey)
    : null;

const demoProducts = [
  {
    id: "demo-101",
    product_code: "CG-SP-000101",
    game_name: "Võ Lâm Truyền Kỳ",
    price: 2500000,
    description: "Trang bị ổn định, nhân vật phát triển lâu dài.",
    status: "approved",
    image: "https://images.unsplash.com/photo-1511512578047-dfb367046420?w=900"
  },
  {
    id: "demo-102",
    product_code: "CG-SP-000102",
    game_name: "MU Online",
    price: 1800000,
    description: "Nhân vật có đồ cơ bản, thông tin rõ ràng.",
    status: "approved",
    image: "https://images.unsplash.com/photo-1542751371-adc38448a05e?w=900"
  },
  {
    id: "demo-103",
    product_code: "CG-SP-000103",
    game_name: "Tam Quốc",
    price: 3200000,
    description: "Đội hình phát triển, nhiều tài nguyên.",
    status: "approved",
    image: "https://images.unsplash.com/photo-1535223289827-42f1e9919769?w=900"
  },
  {
    id: "demo-104",
    product_code: "CG-SP-000104",
    game_name: "Kiếm Thế",
    price: 950000,
    description: "Tài khoản chơi giải trí, có thông tin chi tiết.",
    status: "approved",
    image: "https://images.unsplash.com/photo-1493711662062-fa541adb3fc8?w=900"
  }
];

const CHOGAME_BUILD_ID = "CHOGAME_ADMIN_ROUTE_20261222_V2";

const money = n =>
  new Intl.NumberFormat("vi-VN").format(Number(n) || 0) + " đ";

const productImage = p =>
  p.image ||
  p.image_url ||
  p.image_urls?.[0] ||
  demoProducts[0].image;

function App() {
  const isAdminRoute = window.location.pathname.replace(/\/+$/, "") === "/admin";
  const [tab, setTab] = useState(() => isAdminRoute ? "admin" : "home");
  useEffect(() => {
    // Keep direct /admin visits on the admin screen even while auth/profile loads.
    if (window.location.pathname.replace(/\/+$/, "") === "/admin") setTab("admin");
  }, []);
  const [search, setSearch] = useState("");
  const [gameFilter, setGameFilter] = useState("Tất cả");
  const [products, setProducts] = useState(demoProducts);
  const [orders, setOrders] = useState([]);
  const [user, setUser] = useState(null);
  const [authOpen, setAuthOpen] = useState(false);
  const [authMode, setAuthMode] = useState("login");
  const [authEmail, setAuthEmail] = useState("");
  const [authPassword, setAuthPassword] = useState("");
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
    zalo_phone: "",
    bank_name: "",
    bank_account: "",
    bank_holder: "",
    role: "user"
  });

  const [mobileMenu, setMobileMenu] = useState(false);
  const [adminData, setAdminData] = useState({ profiles: [], products: [], orders: [], transactions: [] });
  const [adminLoading, setAdminLoading] = useState(false);
  const [adminSection, setAdminSection] = useState("overview");
  const [accountSection, setAccountSection] = useState("profile");
  const [myProducts, setMyProducts] = useState([]);
  const [myProductsLoading, setMyProductsLoading] = useState(false);

  const games = useMemo(
    () => [
      "Tất cả",
      ...new Set(
        products
          .map(p => p.game_name || p.game)
          .filter(Boolean)
      )
    ],
    [products]
  );

  const visible = useMemo(
    () =>
      products.filter(
        p =>
          p.status === "approved" &&
          (gameFilter === "Tất cả" ||
            (p.game_name || p.game) === gameFilter) &&
          [
            p.game_name || p.game,
            p.product_code || p.id,
            p.description || p.desc
          ]
            .join(" ")
            .toLowerCase()
            .includes(search.toLowerCase())
      ),
    [products, search, gameFilter]
  );

  const loadProducts = useCallback(async () => {
    if (!supabase) return;

    const { data, error } = await supabase
      .from("products")
      .select("*")
      .eq("status", "approved")
      .order("created_at", { ascending: false });

    if (error) {
      setNotice("Không tải được sản phẩm: " + error.message);
      return;
    }

    const rows = await Promise.all(
      (data || []).map(async p => {
        let image = demoProducts[0].image;
        const first = p.image_urls?.[0];

        if (first) {
          const { data: publicData } = supabase.storage
            .from("product-images")
            .getPublicUrl(first);

          image = publicData?.publicUrl || image;

          const { data: signedData } = await supabase.storage
            .from("product-images")
            .createSignedUrl(first, 3600);

          if (signedData?.signedUrl) {
            image = signedData.signedUrl;
          }
        }

        return { ...p, image };
      })
    );

    setProducts(rows);
  }, []);

  const loadProfile = useCallback(async currentUser => {
    if (!supabase || !currentUser) return;

    const { data, error } = await supabase
      .from("profiles")
      .select("*")
      .eq("id", currentUser.id)
      .maybeSingle();

    if (error) {
      setNotice("Không tải được hồ sơ: " + error.message);
      return;
    }

    if (data) {
      setProfile({
        full_name: data.full_name || "",
        phone: data.phone || "",
        zalo_phone: data.zalo_phone || "",
        bank_name: data.bank_name || "",
        bank_account: data.bank_account || "",
        bank_holder: data.bank_holder || "",
        role: data.role || "user"
      });
    } else {
      setProfile(f => ({
        ...f,
        full_name: currentUser.user_metadata?.full_name || ""
      }));
    }
  }, []);

  const loadOrders = useCallback(async currentUser => {
    if (!supabase || !currentUser) return;

    const { data, error } = await supabase
      .from("orders")
      .select("*")
      .or(
        `buyer_id.eq.${currentUser.id},seller_id.eq.${currentUser.id}`
      )
      .order("created_at", { ascending: false });

    if (error) {
      setNotice("Không tải được đơn hàng: " + error.message);
      return;
    }

    const rows = await Promise.all(
      (data || []).map(async order => {
        const { data: product } = await supabase
          .from("products")
          .select("game_name,price,product_code")
          .eq("id", order.product_id)
          .maybeSingle();

        return {
          ...order,
          code: order.order_code,
          product: product || {
            game_name: "Sản phẩm",
            price: order.amount
          },
          status: order.status
        };
      })
    );

    setOrders(rows);
  }, []);

  useEffect(() => {
    if (!supabase) return;

    let alive = true;

    supabase.auth.getSession().then(async ({ data }) => {
      if (!alive) return;

      const currentUser = data.session?.user || null;
      setUser(currentUser);

      if (currentUser) {
        await Promise.all([
          loadProfile(currentUser),
          loadOrders(currentUser)
        ]);
      }
    });

    const {
      data: { subscription }
    } = supabase.auth.onAuthStateChange((_event, session) => {
      const currentUser = session?.user || null;
      setUser(currentUser);

      if (currentUser) {
        loadProfile(currentUser);
        loadOrders(currentUser);
      } else {
        setOrders([]);
        setProfile({
          full_name: "",
          phone: "",
          zalo_phone: "",
          bank_name: "",
          bank_account: "",
          bank_holder: ""
        });
      }
    });

    return () => {
      alive = false;
      subscription.unsubscribe();
    };
  }, [loadProfile, loadOrders]);

  useEffect(() => {
    loadProducts();
  }, [loadProducts]);

  function signIn() {
    if (!supabase) {
      setNotice("Chưa kết nối Supabase. Kiểm tra cấu hình Vercel.");
      return;
    }

    setAuthMode("login");
    setAuthOpen(true);
  }

  async function handleAuth(e) {
    e.preventDefault();

    if (!supabase) return;

    if (authPassword.length < 6) {
      setNotice("Mật khẩu phải có ít nhất 6 ký tự.");
      return;
    }

    setBusy(true);

    try {
      if (authMode === "register") {
        const { data, error } = await supabase.auth.signUp({
          email: authEmail.trim(),
          password: authPassword
        });

        if (error) throw error;

        if (data.session) {
          setAuthOpen(false);
          setNotice("Đăng ký thành công!");
        } else {
          setNotice("Đã đăng ký. Kiểm tra Gmail để xác nhận tài khoản.");
        }
      } else {
        const { error } = await supabase.auth.signInWithPassword({
          email: authEmail.trim(),
          password: authPassword
        });

        if (error) throw error;

        setAuthOpen(false);
        setAuthPassword("");
        setNotice("Đăng nhập thành công!");
      }
    } catch (error) {
      setNotice("Lỗi: " + error.message);
    } finally {
      setBusy(false);
    }
  }

  async function signOut() {
    if (supabase) {
      const { error } = await supabase.auth.signOut();

      if (error) {
        setNotice(error.message);
        return;
      }
    }

    setUser(null);
    setOrders([]);
    setNotice("Đã đăng xuất.");
  }

  function update(key, value) {
    setForm(current => ({
      ...current,
      [key]: value
    }));
  }

  function submitListing(e) {
    e.preventDefault();

    if (!user) {
      setNotice("Đăng nhập trước khi gửi sản phẩm.");
      return;
    }

    if (
      !form.game.trim() ||
      !form.description.trim() ||
      Number(form.price) < 1000
    ) {
      setNotice("Vui lòng nhập đủ tên game, mô tả và giá hợp lệ.");
      return;
    }

    if (form.images.length < 5 || form.images.length > 10) {
      setNotice("Vui lòng chọn từ 5 đến 10 ảnh.");
      return;
    }

    setShowPolicy(true);
  }

  async function confirmListing() {
    if (!agreed) {
      setNotice("Mày cần đồng ý chính sách trước khi gửi.");
      return;
    }

    if (!supabase || !user) {
      setNotice("Chưa có phiên đăng nhập Supabase hợp lệ.");
      return;
    }

    setBusy(true);

    try {
      const productCode =
        "CG-SP-" + String(Date.now()).slice(-6);

      const paths = [];

      for (const file of form.images) {
        const safeName = file.name.replace(
          /[^a-zA-Z0-9._-]/g,
          "_"
        );

        const path =
          `${user.id}/${Date.now()}-` +
          `${Math.random().toString(36).slice(2, 8)}-${safeName}`;

        const { error: uploadError } = await supabase.storage
          .from("product-images")
          .upload(path, file, { upsert: false });

        if (uploadError) {
          throw new Error(
            "Tải ảnh lỗi: " + uploadError.message
          );
        }

        paths.push(path);
      }
            const payload = {
        product_code: productCode,
        seller_id: user.id,
        game_name: form.game.trim(),
        description: form.description.trim(),
        price: Number(form.price),
        image_urls: paths,
        status: "pending"
      };

      const { error } = await supabase
        .from("products")
        .insert(payload);

      if (error) {
        throw new Error(
          "Gửi sản phẩm lỗi: " + error.message
        );
      }

      setNotice(
        `Đã gửi ${productCode}. Sản phẩm đang chờ quản trị viên duyệt.`
      );

      setShowPolicy(false);
      setForm({
        game: "",
        description: "",
        price: "",
        images: []
      });
      setAgreed(false);
      setTab("orders");
    } catch (error) {
      setNotice(error.message || "Có lỗi khi gửi sản phẩm.");
    } finally {
      setBusy(false);
    }
  }

  async function createOrder(product) {
    if (!user) {
      setNotice("Đăng nhập trước khi đặt mua.");
      return;
    }

    if (String(product.id).startsWith("demo-")) {
      setNotice(
        "Đây là sản phẩm minh họa, chưa thể tạo đơn thật."
      );
      return;
    }

    if (!supabase) {
      setNotice("Chưa kết nối cơ sở dữ liệu.");
      return;
    }

    const code =
      "CG-MDH-" + String(Date.now()).slice(-6);

    const { data, error } = await supabase
      .from("orders")
      .insert({
        order_code: code,
        product_id: product.id,
        buyer_id: user.id,
        seller_id: product.seller_id,
        amount: product.price,
        transfer_content: code.replaceAll("-", ""),
        status: "awaiting_payment"
      })
      .select()
      .single();

    if (error) {
      setNotice("Tạo đơn lỗi: " + error.message);
      return;
    }

    setOrders(current => [
      {
        ...data,
        code,
        product,
        status: data.status
      },
      ...current
    ]);

    setNotice(
      `Đã tạo đơn ${code}. Hiện chưa tích hợp cổng thanh toán hoặc xác minh chuyển khoản tự động.`
    );

    setTab("orders");
  }

  async function saveProfile() {
    if (!supabase || !user) {
      setNotice("Vui lòng đăng nhập trước.");
      return;
    }

    setBusy(true);

    const payload = {
      id: user.id,
      full_name: profile.full_name.trim(),
      phone: profile.phone.trim(),
      zalo_phone: profile.zalo_phone.trim(),
      bank_name: profile.bank_name.trim(),
      bank_account: profile.bank_account.trim(),
      bank_holder: profile.bank_holder.trim()
    };

    const { error } = await supabase
      .from("profiles")
      .upsert(payload, { onConflict: "id" });

    setBusy(false);

    setNotice(
      error
        ? "Lưu hồ sơ lỗi: " + error.message
        : "Đã lưu thông tin hồ sơ."
    );
  }

  async function loadMyProducts() {
    if (!supabase || !user) return;
    setMyProductsLoading(true);
    const { data, error } = await supabase.from("products")
      .select("id,product_code,game_name,description,price,status,rejection_reason,created_at")
      .eq("seller_id", user.id).order("created_at", { ascending: false });
    if (error) setNotice("Không tải được sản phẩm của bạn: " + error.message);
    else setMyProducts(data || []);
    setMyProductsLoading(false);
  }

  async function hideMyProduct(id) {
    if (!supabase || !user) return;
    const { error } = await supabase.from("products").update({ status: "hidden" }).eq("id", id).eq("seller_id", user.id);
    if (error) setNotice("Không thể ẩn sản phẩm: " + error.message);
    else { setNotice("Đã ẩn sản phẩm."); await loadMyProducts(); await loadProducts(); }
  }

  async function loadAdminData() {
    if (!supabase || profile.role !== "admin") {
      setNotice("Tài khoản này không có quyền quản trị.");
      return;
    }
    setAdminLoading(true);
    const names = ["profiles", "products", "orders", "transactions"];
    const queries = [
      supabase.from("profiles").select("id,full_name,phone,zalo_phone,role,created_at").order("created_at", { ascending: false }).limit(500),
      supabase.from("products").select("*").order("created_at", { ascending: false }).limit(500),
      supabase.from("orders").select("*").order("created_at", { ascending: false }).limit(500),
      supabase.from("transactions").select("*").order("created_at", { ascending: false }).limit(500)
    ];
    const results = await Promise.all(queries);
    const updates = {};
    const errors = [];
    results.forEach((result, index) => {
      if (result.error) errors.push(names[index] + ": " + result.error.message);
      else updates[names[index]] = result.data || [];
    });
    setAdminData(current => ({ ...current, ...updates }));
    if (errors.length) setNotice("Một số dữ liệu quản trị chưa tải được: " + errors.join(" | "));
    else setNotice("Đã cập nhật dữ liệu quản trị.");
    setAdminLoading(false);
  }

  async function adminUpdate(table, id, patch) {
    if (!supabase || profile.role !== "admin") return;
    const { error } = await supabase.from(table).update(patch).eq("id", id);
    if (error) { setNotice("Cập nhật thất bại: " + error.message); return; }
    setNotice("Đã cập nhật dữ liệu.");
    await loadAdminData();
    if (table === "products") await loadProducts();
    if (table === "orders") await loadOrders(user);
  }

  // When /admin is opened directly, wait until the signed-in user's profile
  // has loaded, then fetch the admin dashboard data automatically.
  useEffect(() => {
    if (isAdminRoute && user && profile.role === "admin") {
      loadAdminData();
    }
  }, [isAdminRoute, user?.id, profile.role]);

  const nav = [
    ["home", "Trang chủ", Home],
    ["sell", "Đăng bán", PlusCircle],
    ["orders", "Đơn hàng", ClipboardList],
    ["account", "Tài khoản", UserRound]
  ];

  const currentTab = isAdminRoute ? "admin" : tab;

  return (
    <div className="app">
      <header className="topbar">
        <button
          className="brand"
          onClick={() => { if (isAdminRoute) window.location.href = "/"; else setTab("home"); }}
        >
          <span className="horse">♞</span>
          <span>
            CHỢ<span className="gold">GAME</span>
            <small>CHỢ GIAO DỊCH GAME</small>
          </span>
        </button>

        {!isAdminRoute && <div className="desktop-nav">
          {nav.map(([id, label, Icon]) => (
            <button
              className={currentTab === id ? "active" : ""}
              onClick={() => setTab(id)}
              key={id}
            >
              <Icon size={17} />
              {label}
            </button>
          ))}
        </div>}
        {isAdminRoute && <button className="login" onClick={() => { window.location.href = "/"; }}>Về trang chủ</button>}

        {user && profile.role === "admin" && (
          <button className={currentTab === "admin" ? "active" : ""} onClick={() => { setTab("admin"); loadAdminData(); }}>
            <ShieldCheck size={17} /> Quản trị
          </button>
        )}

        <div className="top-actions">
          {user ? (
            <button
              className="user-pill"
              onClick={() => { if (!isAdminRoute) setTab("account"); }}
            >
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

      {!isAdminRoute && mobileMenu && (
        <div className="mobile-menu">
          {nav.map(([id, label, Icon]) => (
            <button
              onClick={() => {
                setTab(id);
                setMobileMenu(false);
              }}
              key={id}
            >
              <Icon size={18} />
              {label}
            </button>
          ))}
          {user && profile.role === "admin" && (
            <button onClick={() => { setTab("admin"); setMobileMenu(false); loadAdminData(); }}><ShieldCheck size={18} /> Quản trị</button>
          )}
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
        {currentTab === "home" && (
          <>
            <section className="hero">
              <div>
                <div className="eyebrow">
                  SÀN GIAO DỊCH TÀI KHOẢN GAME
                </div>

                <h1>
                  SĂN ACC CHẤT.
                  <br />
                  <span>GIAO DỊCH AN TÂM.</span>
                </h1>

                <p>
                  Tìm kiếm tài khoản game phù hợp. Thông tin sản phẩm
                  được kiểm duyệt trước khi hiển thị.
                </p>

                <button
                  className="primary"
                  onClick={() =>
                    document
                      .getElementById("market")
                      ?.scrollIntoView({ behavior: "smooth" })
                  }
                >
                  Khám phá tài khoản
                  <ChevronRight size={18} />
                </button>
              </div>

              <div className="hero-mark">
                ♞
                <span>CHỢGAME</span>
              </div>
            </section>

            <section id="market" className="market">
              <div className="section-head">
                <div>
                  <div className="eyebrow">CHỢ TÀI KHOẢN</div>
                  <h2>Tài khoản đang bán</h2>
                </div>
                <span className="muted">
                  {visible.length} sản phẩm
                </span>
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
                  <article
                    className="product"
                    key={product.id}
                  >
                    <div className="product-img">
                      <img
                        src={productImage(product)}
                        alt={
                          product.game_name ||
                          product.game ||
                          "Ảnh tài khoản game"
                        }
                      />
                      <span className="verified">
                        <ShieldCheck size={14} />
                        Đã duyệt
                      </span>
                    </div>

                    <div className="product-body">
                      <div className="product-code">
                        {product.product_code || product.id}
                      </div>

                      <h3>
                        {product.game_name || product.game}
                      </h3>

                      <p className="desc">
                        {product.description || product.desc}
                      </p>

                      <div className="product-foot">
                        <strong>{money(product.price)}</strong>
                        <button
                          onClick={() => createOrder(product)}
                        >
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

        {currentTab === "sell" && (
          <section className="form-wrap">
            <div className="section-head">
              <div>
                <div className="eyebrow">
                  DÀNH CHO NGƯỜI BÁN
                </div>
                <h2>Đăng bán tài khoản</h2>
                <p className="muted">
                  Sản phẩm sẽ được quản trị viên kiểm duyệt
                  trước khi công khai.
                </p>
              </div>
            </div>

            {!user && (
              <div className="callout">
                Đăng nhập để gửi sản phẩm.
                <button onClick={signIn}>Đăng nhập</button>
              </div>
            )}

            <form
              className="listing-form"
              onSubmit={submitListing}
            >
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
                  onChange={e =>
                    update("description", e.target.value)
                  }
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
                    update(
                      "images",
                      Array.from(e.target.files || []).slice(0, 10)
                    )
                  }
                />
                <small>{form.images.length} ảnh đã chọn</small>
              </label>

              <div className="callout">
                <ShieldCheck size={19} />
                Không đưa mật khẩu, OTP, số điện thoại hoặc Zalo
                vào ảnh/mô tả công khai.
              </div>

              <button className="primary full" type="submit">
                Chốt đăng bán
                <ChevronRight size={18} />
              </button>
            </form>
          </section>
        )}
                {currentTab === "orders" && (
          <section className="form-wrap">
            <div className="eyebrow">THEO DÕI GIAO DỊCH</div>
            <h2>Đơn hàng</h2>

            {orders.length ? (
              orders.map(order => (
                <div
                  className="order"
                  key={order.id || order.code}
                >
                  <Package />
                  <div>
                    <b>{order.order_code || order.code}</b>
                    <p>
                      {order.product?.game_name ||
                        order.product?.game ||
                        "Đơn hàng"}{" "}
                      · {money(order.amount ?? order.product?.price)}
                    </p>
                    <small>{order.status}</small>
                  </div>
                  <span className="pending">
                    {order.status}
                  </span>
                </div>
              ))
            ) : (
              <div className="empty">
                <ClipboardList size={32} />
                <h3>Chưa có đơn hàng</h3>
                <p>
                  Các giao dịch mua bán của mày sẽ hiển thị tại đây.
                </p>
                <button
                  className="primary"
                  onClick={() => setTab("home")}
                >
                  Xem tài khoản
                </button>
              </div>
            )}
          </section>
        )}

        {currentTab === "admin" && (
          <section className="form-wrap">
            <div className="eyebrow">KHU VỰC RIÊNG · ADMIN</div>
            <h2>Bảng điều khiển CHỢGAME</h2>
            <small data-build={CHOGAME_BUILD_ID}>Mã phiên bản: {CHOGAME_BUILD_ID}</small>
            {!user ? (
              <div className="empty">
                <ShieldCheck size={32} />
                <h3>Đăng nhập tài khoản quản trị</h3>
                <p>Đăng nhập bằng Gmail đã được cấp role admin trong Supabase.</p>
                <button className="primary" onClick={signIn}>Đăng nhập</button>
              </div>
            ) : profile.role !== "admin" ? (
              <div className="empty">Tài khoản này không có quyền quản trị.</div>
            ) : <>
              <div className="filters">
                {[ ["overview","Tổng quan"], ["profiles","Thành viên"], ["products","Sản phẩm"], ["orders","Đơn hàng"], ["transactions","Giao dịch"] ].map(([key,label]) => <button key={key} className={adminSection===key?"primary":""} onClick={()=>setAdminSection(key)}>{label}</button>)}
                <button onClick={loadAdminData}>Tải lại</button>
              </div>
              {adminLoading ? <div className="empty">Đang tải dữ liệu...</div> : adminSection === "overview" ? (
                <div className="product-grid">
                  {[ ["Thành viên",adminData.profiles.length], ["Sản phẩm",adminData.products.length], ["Đơn hàng",adminData.orders.length], ["Giao dịch",adminData.transactions.length] ].map(([label,value]) => <article className="product" key={label}><div className="product-body"><div className="eyebrow">{label}</div><h2>{value}</h2></div></article>)}
                </div>
              ) : adminSection === "profiles" ? <div className="admin-list">{adminData.profiles.map(row=><article className="order" key={row.id}><div><b>{row.full_name || "Chưa cập nhật tên"}</b><p>{row.phone || "Chưa có SĐT"} · {row.id}</p><small>Vai trò: {row.role || "user"}</small></div></article>)}</div>
              : adminSection === "products" ? <div className="admin-list">{adminData.products.map(row=><article className="order" key={row.id}><div><b>{row.product_code || row.id} · {row.game_name}</b><p>{money(row.price)} · {row.status}</p><small>{row.description}</small></div><div className="admin-actions"><button onClick={()=>adminUpdate("products",row.id,{status:"approved",rejection_reason:null})}>Duyệt</button><button onClick={()=>{const reason=window.prompt("Lý do từ chối sản phẩm:");if(reason)adminUpdate("products",row.id,{status:"rejected",rejection_reason:reason});}}>Từ chối</button></div></article>)}</div>
              : adminSection === "orders" ? <div className="admin-list">{adminData.orders.map(row=><article className="order" key={row.id}><div><b>{row.order_code || row.id}</b><p>{money(row.amount)} · {row.status}</p><small>Buyer: {row.buyer_id} · Seller: {row.seller_id}</small></div><select value={row.status || ""} onChange={e=>adminUpdate("orders",row.id,{status:e.target.value})}><option value="awaiting_payment">Chờ thanh toán</option><option value="payment_reported">Đã báo chuyển khoản</option><option value="paid">Đã xác nhận tiền</option><option value="delivered">Đã bàn giao</option><option value="completed">Hoàn tất</option><option value="cancelled">Đã hủy</option><option value="disputed">Tranh chấp</option></select></article>)}</div>
              : <div className="admin-list">{adminData.transactions.map(row=><article className="order" key={row.id}><div><b>Giao dịch #{row.id}</b><p>{money(row.amount)} · {row.status}</p><small>Đơn: {row.order_id} · {row.payment_method || "Chưa rõ phương thức"}</small></div><select value={row.status || ""} onChange={e=>adminUpdate("transactions",row.id,{status:e.target.value})}><option value="pending">Đang chờ</option><option value="confirmed">Đã xác nhận</option><option value="failed">Thất bại</option><option value="refunded">Đã hoàn tiền</option></select></article>)}</div>}
              <p className="muted">Lưu ý: thao tác quản trị chỉ hoạt động khi chính sách RLS của Supabase cho phép admin. Cập nhật trạng thái tại đây không tự xác nhận tiền ngân hàng, không thực hiện hoàn tiền hoặc chuyển tiền thật.</p>
            </>}
          </section>
        )}

        {currentTab === "account" && !isAdminRoute && (
          <section className="form-wrap">
            <div className="eyebrow">THÔNG TIN CÁ NHÂN</div>
            <h2>Tài khoản</h2>

            {user ? (
              <>
                <div className="filters account-actions">
                  <button className={accountSection === "profile" ? "primary" : ""} onClick={() => setAccountSection("profile")}>Hồ sơ</button>
                  <button className={accountSection === "listings" ? "primary" : ""} onClick={() => { setAccountSection("listings"); loadMyProducts(); }}><Store size={16}/> Sản phẩm của tôi</button>
                  <button className={accountSection === "wallet" ? "primary" : ""} onClick={() => setAccountSection("wallet")}><Wallet size={16}/> Ví & nạp/rút</button>
                </div>
                {accountSection === "listings" ? (
                  <div className="account-panel">
                    <div className="row-between"><h3>Sản phẩm đã đăng</h3><button onClick={loadMyProducts}><RefreshCw size={15}/> Tải lại</button></div>
                    {myProductsLoading ? <div className="empty">Đang tải sản phẩm...</div> : myProducts.length ? myProducts.map(item => (
                      <article className="order" key={item.id}><div><b>{item.product_code || item.id} · {item.game_name}</b><p>{money(item.price)} · Trạng thái: {item.status}</p>{item.rejection_reason && <small>Lý do: {item.rejection_reason}</small>}</div><div className="admin-actions"><button onClick={() => setNotice("Chức năng sửa nội dung đang được bổ sung; hiện tại có thể ẩn tin và đăng lại.")}><Pencil size={15}/> Sửa</button><button onClick={() => hideMyProduct(item.id)}><Eye size={15}/> Ẩn</button></div></article>
                    )) : <div className="empty">Bạn chưa có sản phẩm nào. Vào mục Đăng bán để tạo tin mới.</div>}
                  </div>
                ) : accountSection === "wallet" ? (
                  <div className="account-panel wallet-panel"><div className="eyebrow">VÍ CHỢGAME</div><h3>Số dư khả dụng: 0 đ</h3><p>Nạp tiền và rút tiền thật chưa được kết nối với đơn vị thanh toán. Hai thao tác này chưa khả dụng; không chuyển tiền vào tài khoản cá nhân ngoài hệ thống.</p><div className="filters"><button disabled>Nạp tiền · Chưa tích hợp</button><button disabled>Rút tiền · Chưa tích hợp</button></div><p className="muted">Sau khi tích hợp đơn vị thanh toán phù hợp, ví sẽ hiển thị số dư và lịch sử nạp/rút thực tế.</p></div>
                ) : (
                <>
                <div className="profile">
                  <div className="avatar">
                    {(user.email || "U")[0].toUpperCase()}
                  </div>

                  <div>
                    <b>
                      {user.user_metadata?.full_name ||
                        "Thành viên CHỢGAME"}
                    </b>
                    <p>{user.email}</p>
                    <small>Đăng nhập bằng Gmail</small>
                  </div>
                </div>

                <h3>Thông tin liên hệ & nhận tiền</h3>

                <div className="listing-form">
                  <label>
                    Họ và tên
                    <input
                      value={profile.full_name}
                      onChange={e =>
                        setProfile({
                          ...profile,
                          full_name: e.target.value
                        })
                      }
                    />
                  </label>

                  <div className="two">
                    <label>
                      Số điện thoại
                      <input
                        value={profile.phone}
                        onChange={e =>
                          setProfile({
                            ...profile,
                            phone: e.target.value
                          })
                        }
                      />
                    </label>

                    <label>
                      Zalo
                      <input
                        value={profile.zalo_phone}
                        onChange={e =>
                          setProfile({
                            ...profile,
                            zalo_phone: e.target.value
                          })
                        }
                      />
                    </label>
                  </div>

                  <label>
                    Ngân hàng
                    <input
                      value={profile.bank_name}
                      onChange={e =>
                        setProfile({
                          ...profile,
                          bank_name: e.target.value
                        })
                      }
                    />
                  </label>

                  <div className="two">
                    <label>
                      Số tài khoản
                      <input
                        value={profile.bank_account}
                        onChange={e =>
                          setProfile({
                            ...profile,
                            bank_account: e.target.value
                          })
                        }
                      />
                    </label>

                    <label>
                      Chủ tài khoản
                      <input
                        value={profile.bank_holder}
                        onChange={e =>
                          setProfile({
                            ...profile,
                            bank_holder: e.target.value
                          })
                        }
                      />
                    </label>
                  </div>

                  <button
                    className="primary"
                    disabled={busy}
                    onClick={saveProfile}
                  >
                    {busy ? "Đang lưu..." : "Lưu thông tin"}
                  </button>
                </div>

                <button className="logout" onClick={signOut}>
                  <LogOut size={17} />
                  Đăng xuất
                </button>
                </>
                )}
              </>
            ) : (
              <div className="empty">
                <UserRound size={32} />
                <h3>Đăng nhập để quản lý tài khoản</h3>
                <button className="primary" onClick={signIn}>
                  Đăng nhập bằng Gmail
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
        <p>
          Chợ giao dịch tài khoản game · Giao dịch minh bạch,
          thông tin rõ ràng.
        </p>
        <small>© 2026 CHỢGAME. Bản phát triển ban đầu.</small>
      </footer>

      {!isAdminRoute && <nav className="bottom-nav">
        {nav.map(([id, label, Icon]) => (
          <button
            key={id}
            className={currentTab === id ? "active" : ""}
            onClick={() => setTab(id)}
          >
            <Icon size={20} />
            <span>{label}</span>
          </button>
        ))}
      </nav>}

      {authOpen && (
        <div className="modal-back">
          <div className="modal">
            <button
              className="modal-x"
              onClick={() => setAuthOpen(false)}
            >
              <X />
            </button>

            <div className="eyebrow">THÀNH VIÊN CHỢGAME</div>

            <h2>
              {authMode === "login" ? "Đăng nhập" : "Tạo tài khoản"}
            </h2>

            <form className="listing-form" onSubmit={handleAuth}>
              <label>
                Địa chỉ Gmail
                <input
                  type="email"
                  required
                  value={authEmail}
                  onChange={e => setAuthEmail(e.target.value)}
                  placeholder="example@gmail.com"
                />
              </label>

              <label>
                Mật khẩu
                <input
                  type="password"
                  required
                  minLength={6}
                  value={authPassword}
                  onChange={e => setAuthPassword(e.target.value)}
                  placeholder="Ít nhất 6 ký tự"
                />
              </label>

              <button
                type="submit"
                className="primary full"
                disabled={busy}
              >
                {busy
                  ? "Đang xử lý..."
                  : authMode === "login"
                    ? "Đăng nhập"
                    : "Đăng ký tài khoản"}
              </button>
            </form>

            <p>
              {authMode === "login"
                ? "Chưa có tài khoản? "
                : "Đã có tài khoản? "}

              <button
                type="button"
                onClick={() => {
                  setAuthMode(
                    authMode === "login" ? "register" : "login"
                  );
                }}
              >
                {authMode === "login" ? "Đăng ký ngay" : "Đăng nhập"}
              </button>
            </p>
          </div>
        </div>
      )}

      {showPolicy && (
        <div className="modal-back">
          <div className="modal">
            <button
              className="modal-x"
              onClick={() => setShowPolicy(false)}
            >
              <X />
            </button>

            <div className="eyebrow">ĐỌC TRƯỚC KHI GỬI</div>
            <h2>Chính sách đăng bán</h2>

            <div className="policy-text">
              <p>
                1. Người bán cam kết có quyền chuyển nhượng tài khoản
                và cung cấp thông tin chính xác.
              </p>
              <p>
                2. Không đăng mật khẩu, OTP, thông tin liên hệ hoặc
                dữ liệu riêng tư trong nội dung công khai.
              </p>
              <p>
                3. Người bán phối hợp với người mua và quản trị viên
                để bàn giao tài khoản, không tự ý thu hồi hoặc thay
                đổi trong thời gian giao dịch.
              </p>
              <p>
                4. CHỢGAME dự kiến thu phí 5% trên giao dịch thành
                công; mức phí phải được công bố trước khi áp dụng.
              </p>
              <p>
                5. Tranh chấp được quản trị viên xem xét theo bằng
                chứng và chính sách hoàn tiền công bố.
              </p>
              <p>
                6. Việc chuyển nhượng phải tuân thủ điều khoản của
                nhà phát hành game và nhà cung cấp tài khoản.
              </p>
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
              {busy
                ? "Đang gửi..."
                : "Xác nhận gửi kiểm duyệt"}
            </button>
          </div>
        </div>
      )}
    </div>
  );
}

createRoot(document.getElementById("root")).render(<App />);