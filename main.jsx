import React, { useMemo, useState, useEffect, useCallback, useRef } from "react";
import { createRoot } from "react-dom/client";
import { createClient } from "@supabase/supabase-js";
import { Capacitor } from "@capacitor/core";
import { App as NativeApp } from "@capacitor/app";
import { Browser } from "@capacitor/browser";
import {
  Home, PlusCircle, ClipboardList, UserRound, Search, Gavel,
  ShieldCheck, Menu, X, Upload, LogIn, LogOut, Bell, MessageCircle, Send, CheckCheck, Headphones, Paperclip, Image as ImageIcon,
  Package, ChevronRight, Info, Filter, Wallet, Store, RefreshCw, Eye, Pencil,
  CheckCircle2, AlertCircle, Trash2
} from "lucide-react";
import "./style.css";

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL;
const supabaseKey =
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
  import.meta.env.VITE_SUPABASE_ANON_KEY;

const supabase =
  supabaseUrl && supabaseKey
    ? createClient(supabaseUrl, supabaseKey, {
        auth: {
          flowType: "pkce",
          persistSession: true,
          autoRefreshToken: true,
          detectSessionInUrl: true
        }
      })
    : null;

const GOOGLE_OAUTH_LOCK_KEY = "chogame_google_oauth_pending_until";
const NATIVE_AUTH_REDIRECT_URL = "vn.chogame.app://auth/callback";
const clearGoogleOAuthLock = () => {
  try { window.localStorage.removeItem(GOOGLE_OAUTH_LOCK_KEY); } catch {}
};
const orderChatStorageKey = userId => "chogame_active_order_chat_" + userId;

const MIN_LISTING_PRICE = 50000;
const CHOGAME_BUILD_ID = "CHOGAME_CAPACITOR_NATIVE_V67_20261228";

const money = n =>
  new Intl.NumberFormat("vi-VN").format(Number(n) || 0) + " đ";

const formatAuctionCountdown = remainingMs => {
  if (!Number.isFinite(remainingMs)) return "—";
  const totalSeconds = Math.max(0, Math.floor(remainingMs / 1000));
  const minutes = Math.floor(totalSeconds / 60);
  const seconds = totalSeconds % 60;
  const hours = Math.floor(minutes / 60);
  const days = Math.floor(hours / 24);
  const mm = minutes % 60;
  const hh = hours % 24;
  if (days) return `${days} ngày ${String(hh).padStart(2,"0")}:${String(mm).padStart(2,"0")}:${String(seconds).padStart(2,"0")}`;
  if (hours) return `${String(hours).padStart(2,"0")}:${String(mm).padStart(2,"0")}:${String(seconds).padStart(2,"0")}`;
  return `${String(minutes).padStart(2,"0")}:${String(seconds).padStart(2,"0")}`;
};

const productImage = p =>
  p.image ||
  p.image_url ||
  p.image_urls?.[0] ||
  "";

// Product records store private-looking object paths, not browser-ready URLs.
// The product-images bucket is public, so resolve each stored path to its public URL.
const productImageUrl = value => {
  if (!value) return "";
  if (value.startsWith("http://") || value.startsWith("https://")) return value;
  if (!supabase) return "";
  const { data } = supabase.storage.from("product-images").getPublicUrl(value);
  return data?.publicUrl || "";
};

function App() {
  const isAdminRoute = window.location.pathname.replace(/\/+$/, "") === "/admin";
  const [tab, setTab] = useState("home");
  const [search, setSearch] = useState("");
  const [gameFilter, setGameFilter] = useState("Tất cả");
  const [marketFilter, setMarketFilter] = useState("all");
  const [auctionClockNow, setAuctionClockNow] = useState(Date.now());
  const [auctionBidAmount, setAuctionBidAmount] = useState("");
  const [auctionBidBusy, setAuctionBidBusy] = useState(false);
  const [auctionBidHistory, setAuctionBidHistory] = useState([]);
  const [auctionBidHistoryLoading, setAuctionBidHistoryLoading] = useState(false);
  const [products, setProducts] = useState([]);
  const [orders, setOrders] = useState([]);
  const [user, setUser] = useState(null);
  const [authReady, setAuthReady] = useState(false);
  const [profileReady, setProfileReady] = useState(false);
  const [authOpen, setAuthOpen] = useState(false);
  const oauthStartingRef = useRef(false);
  const nativeOAuthHandledRef = useRef(new Set());

  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState("");
  const [showPolicy, setShowPolicy] = useState(false);
  const [agreed, setAgreed] = useState(false);

  const [form, setForm] = useState({
    game: "",
    description: "",
    price: "",
    listingType: "fixed",
    auctionMinIncrement: "10000",
    auctionCountdownMinutes: "10",
    loginName: "",
    loginPassword: "",
    deliveryNote: "",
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
  const [adminData, setAdminData] = useState({
    profiles: [], products: [], orders: [], transactions: [],
    wallet_accounts: [], wallet_ledger: [], deposit_requests: [],
    withdrawal_requests: [], order_escrows: [], order_payouts: [], order_refunds: [], platform_fee_ledger: [], account_penalties: [],
    revenue_summary: {}, bank_transactions: [], platform_withdrawals: [], finance_overview: {},
    platform_settings: [], support_tickets: [], support_archives: [], completed_products: []
  });
  const [adminLoading, setAdminLoading] = useState(false);
  const [adminAuctions, setAdminAuctions] = useState([]);
  const [adminAuctionsLoading, setAdminAuctionsLoading] = useState(false);
  const [adminAuctionsError, setAdminAuctionsError] = useState("");
  const [adminAuctionFilter, setAdminAuctionFilter] = useState("all");
  const [expandedAdminAuctionId, setExpandedAdminAuctionId] = useState(null);
  const [violationBusy, setViolationBusy] = useState(false);
  const [adminErrors, setAdminErrors] = useState({});
  const [selectedMember, setSelectedMember] = useState(null);
  const [memberDirectorySearch, setMemberDirectorySearch] = useState("");
  const [memberActivity, setMemberActivity] = useState(null);
  const [memberActivityLoading, setMemberActivityLoading] = useState(false);
  const [memberActivityTab, setMemberActivityTab] = useState("overview");
  const [memberActivityFocusId, setMemberActivityFocusId] = useState(null);
  const [memberActivitySelectedTicketId, setMemberActivitySelectedTicketId] = useState(null);
  const [feePercent, setFeePercent] = useState("5");
  const [wallet, setWallet] = useState({ available_balance: 0, held_balance: 0, withdrawal_pending_balance: 0 });
  const [walletLedger, setWalletLedger] = useState([]);
  const [accountPenalties, setAccountPenalties] = useState([]);
  const [depositRequests, setDepositRequests] = useState([]);
  const [withdrawalRequests, setWithdrawalRequests] = useState([]);
  const [depositAmount, setDepositAmount] = useState("");
  const [withdrawalAmount, setWithdrawalAmount] = useState("");
  const [depositTicket, setDepositTicket] = useState(null);
  const [depositModalOpen, setDepositModalOpen] = useState(false);
  const knownWithdrawalIdsRef = useRef({ initialized: false, ids: new Set() });
  const knownDepositReportIdsRef = useRef({ initialized: false, ids: new Set() });
  const [depositBankCode, setDepositBankCode] = useState("MBBank");
  const [depositBankAccount, setDepositBankAccount] = useState("5881075688888");
  const [depositAccountName, setDepositAccountName] = useState("LUONG CHI THIEN");
  const [payoutBankCode, setPayoutBankCode] = useState("MBBank");
  const [payoutBankAccount, setPayoutBankAccount] = useState("");
  const [payoutAccountName, setPayoutAccountName] = useState("");
  const [platformWithdrawAmount, setPlatformWithdrawAmount] = useState("");
  const [platformWithdrawalProofFiles, setPlatformWithdrawalProofFiles] = useState({});
  const [walletBusy, setWalletBusy] = useState(false);
  const [adminSection, setAdminSection] = useState("overview");
  const [adminStatusFilter, setAdminStatusFilter] = useState("pending");
  const [accountSection, setAccountSection] = useState("profile");
  const [walletView, setWalletView] = useState("overview");
  const [notificationFilter, setNotificationFilter] = useState("all");
  const [orderView, setOrderView] = useState("all");
  const [expandedOrderId, setExpandedOrderId] = useState(null);
  const [myProductTypeFilter, setMyProductTypeFilter] = useState("all");
  const [myProducts, setMyProducts] = useState([]);
  const [myProductsLoading, setMyProductsLoading] = useState(false);
  const [myProductsFilter, setMyProductsFilter] = useState("approved");
  const [editingProduct, setEditingProduct] = useState(null);
  const [selectedAdminProduct, setSelectedAdminProduct] = useState(null);
  const [selectedAdminOrder, setSelectedAdminOrder] = useState(null);
  const [selectedCompletedProduct, setSelectedCompletedProduct] = useState(null);
  const [selectedPurchaseProduct, setSelectedPurchaseProduct] = useState(null);
  const [auctionWinnerNotice, setAuctionWinnerNotice] = useState(null);
  const [handoverSuccessNotice, setHandoverSuccessNotice] = useState(null);
  const handoverStateRef = useRef({ userId: null, initialized: false, states: new Map() });
  const [selectedPurchaseImageIndex, setSelectedPurchaseImageIndex] = useState(0);
  const [purchasePolicyAgreed, setPurchasePolicyAgreed] = useState(false);
  const [adminSearch, setAdminSearch] = useState("");
  const [notifications, setNotifications] = useState([]);
  const [notificationsOpen, setNotificationsOpen] = useState(false);
  const [adminNotificationHasMore, setAdminNotificationHasMore] = useState(false);
  const [adminNotificationLoadingMore, setAdminNotificationLoadingMore] = useState(false);
  const notificationOpeningRef = useRef(false);
  const [supportTickets, setSupportTickets] = useState([]);
  const [supportTicketId, setSupportTicketId] = useState(null);
  const [supportArchiveSelection, setSupportArchiveSelection] = useState(null);
  const [supportMessages, setSupportMessages] = useState([]);
  const [supportSubject, setSupportSubject] = useState("");
  const [supportNewMessage, setSupportNewMessage] = useState("");
  const [supportReply, setSupportReply] = useState("");
  const [supportAttachment, setSupportAttachment] = useState(null);
  const [supportReplyAttachment, setSupportReplyAttachment] = useState(null);
  const [supportConversationOpen, setSupportConversationOpen] = useState(false);
  const [supportResolutionSummary, setSupportResolutionSummary] = useState("");
  const [supportLoading, setSupportLoading] = useState(false);

  const [activeOrderChatId, setActiveOrderChatId] = useState(null);
  const restoredOrderChatUserRef = useRef(null);
  const orderChatMessagesRef = useRef(null);
  const [orderChatMessages, setOrderChatMessages] = useState([]);
  const [orderChatLoading, setOrderChatLoading] = useState(false);
  const [orderChatBlocks, setOrderChatBlocks] = useState([]);
  const [orderChatWarning, setOrderChatWarning] = useState("");
  const [orderChatDraft, setOrderChatDraft] = useState("");
  const [orderChatBusy, setOrderChatBusy] = useState(false);
  const [clockNow, setClockNow] = useState(Date.now());
  const [orderAdminReason, setOrderAdminReason] = useState("");
  const [violationDefaultingParty, setViolationDefaultingParty] = useState("");
  const [timeoutDefaultingParty, setTimeoutDefaultingParty] = useState("");
  const [timeoutAdminReason, setTimeoutAdminReason] = useState("");
  const [escrowActionBusy, setEscrowActionBusy] = useState(false);
  const [depositProofFiles, setDepositProofFiles] = useState({});
  const [withdrawalProofFiles, setWithdrawalProofFiles] = useState({});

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
      products.filter(p => {
        const isAuction = p.listing_type === "auction";
        const matchesType = marketFilter === "all"
          || (marketFilter === "auction" && isAuction)
          || (marketFilter === "fixed" && !isAuction);
        const auctionIsOpen = p.listing_type !== "auction"
          || ["waiting_first_bid","active"].includes(p.auction?.auction_status);
        return p.status === "approved" && auctionIsOpen && matchesType
          && (gameFilter === "Tất cả" || (p.game_name || p.game) === gameFilter)
          && [p.game_name || p.game,p.product_code || p.id,p.description || p.desc]
            .join(" ").toLowerCase().includes(search.toLowerCase());
      }),
    [products, search, gameFilter, marketFilter]
  );

  const hasAuctionListings = products.some(p => p.listing_type === "auction");
  const hasActiveAuctions = products.some(p => p.auction?.auction_status === "active");

  const loadProducts = useCallback(async () => {
    if (!supabase) {
      setProducts([]);
      setNotice("CHỢGAME chưa kết nối cơ sở dữ liệu. Kiểm tra VITE_SUPABASE_URL và VITE_SUPABASE_PUBLISHABLE_KEY trên Vercel.");
      return;
    }

    try { await supabase.rpc("chogame_finalize_expired_auctions"); } catch {}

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
        let image = "";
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

    const { data: auctionRows } = await supabase.rpc("chogame_list_auction_summaries");
    const auctionByProduct = new Map((auctionRows || []).map(row => [row.product_id, row]));
    const productsWithAuctions = rows.map(product => ({...product,auction:auctionByProduct.get(product.id)||null}));
    setProducts(productsWithAuctions);
    setSelectedPurchaseProduct(current => current
      ? (productsWithAuctions.find(product => product.id === current.id) || current)
      : current);
  }, []);

  const loadProfile = useCallback(async currentUser => {
    if (!supabase || !currentUser) {
      setProfileReady(true);
      return;
    }

    try {
      const { data, error } = await supabase
        .from("profiles")
        .select("*")
        .eq("id", currentUser.id)
        .maybeSingle();

      if (error) throw error;

      setProfile({
        full_name: data?.full_name || currentUser.user_metadata?.full_name || "",
        phone: data?.phone || "",
        zalo_phone: data?.zalo_phone || "",
        bank_name: data?.bank_name || "",
        bank_account: data?.bank_account || "",
        bank_holder: data?.bank_holder || "",
        role: data?.role === "admin" ? "admin" : "user"
      });
    } catch (error) {
      setProfile({
        full_name: "",
        phone: "",
        zalo_phone: "",
        bank_name: "",
        bank_account: "",
        bank_holder: "",
        role: "user"
      });
      setNotice("Không tải được hồ sơ: " + error.message);
    } finally {
      setProfileReady(true);
    }
  }, []);

  const loadOrders = useCallback(async currentUser => {
    if (!supabase || !currentUser) return;
    const { data, error } = await supabase.from("orders").select("*")
      .or(`buyer_id.eq.${currentUser.id},seller_id.eq.${currentUser.id}`)
      .order("created_at", { ascending: false });
    if (error) { setNotice("Không tải được đơn hàng: " + error.message); return; }
    const orderRows = data || [];
    const ids = orderRows.map(row => row.id).filter(Boolean);
    let escrowByOrder = {};
    if (ids.length) {
      const { data: escrows } = await supabase.from("order_escrows").select("*").in("order_id", ids);
      escrowByOrder = Object.fromEntries((escrows || []).map(row => [row.order_id, row]));
    }
    const rows = await Promise.all(orderRows.map(async order => {
      const { data: product } = await supabase.from("products")
        .select("game_name,price,product_code,listing_type").eq("id", order.product_id).maybeSingle();
      return {
        ...order,
        code: order.order_code,
        product: product || { game_name: "Sản phẩm", price: order.amount },
        escrow: escrowByOrder[order.id] || null
      };
    }));
    setOrders(rows);
    return rows;
  }, []);

  async function loadWallet(currentUser = user) {
    if (!supabase || !currentUser) return;
    const [accountResult, ledgerResult, depositsResult, withdrawalsResult, penaltiesResult] = await Promise.all([
      supabase.from("wallet_accounts").select("*").eq("user_id", currentUser.id).maybeSingle(),
      supabase.from("wallet_ledger").select("*").eq("user_id", currentUser.id).order("created_at", { ascending: false }).limit(100),
      supabase.from("deposit_requests").select("*").eq("user_id", currentUser.id).order("created_at", { ascending: false }).limit(50),
      supabase.from("withdrawal_requests").select("*").eq("user_id", currentUser.id).order("created_at", { ascending: false }).limit(50),
      supabase.from("chogame_account_penalties").select("*").eq("user_id", currentUser.id).order("created_at", { ascending: false }).limit(100)
    ]);
    const failed = [accountResult, ledgerResult, depositsResult, withdrawalsResult, penaltiesResult].find(x => x.error);
    if (failed) {
      setNotice("Chưa đọc được ví. Cần chạy migration ví trong Supabase trước: " + failed.error.message);
      return;
    }
    setWallet(accountResult.data || { available_balance: 0, held_balance: 0, withdrawal_pending_balance: 0 });
    setWalletLedger(ledgerResult.data || []);
    setAccountPenalties(penaltiesResult.data || []);
    const depositRows = depositsResult.data || [];
    setDepositRequests(depositRows);
    setWithdrawalRequests(withdrawalsResult.data || []);

    // A SePay webhook may confirm the transfer while the member has the wallet open.
    const currentTicket = depositRows.find(row => row.id === depositTicket?.id);
    if (currentTicket?.status === "confirmed" && depositTicket?.status !== "confirmed") {
      setDepositTicket(null);
      setDepositModalOpen(false);
      setNotice("SePay đã xác nhận tiền vào tài khoản. Ví CHỢGAME đã được cộng " + money(currentTicket.amount) + ".");
    }

    // Rebuild the same dynamic QR when a member returns to the wallet page.
    const savedTicket = depositRows.find(row => row.id === depositTicket?.id && ["pending", "reported"].includes(row.status))
      || depositRows.find(row => ["pending", "reported"].includes(row.status) && row.bank_account && row.bank_code);
    if (savedTicket && savedTicket.bank_account && savedTicket.bank_code && savedTicket.transfer_content) {
      const query = new URLSearchParams({
        acc: savedTicket.bank_account,
        bank: savedTicket.bank_code,
        amount: String(savedTicket.amount),
        des: savedTicket.transfer_content
      });
      setDepositTicket({
        ...savedTicket,
        request_code: savedTicket.request_code || savedTicket.transfer_content,
        qr_url: "https://vietqr.app/img?" + query.toString()
      });
    } else {
      setDepositTicket(null);
    }
  }

  async function requestWalletDeposit(e) {
    e.preventDefault();
    const amount = Number(depositAmount);
    if (!Number.isSafeInteger(amount) || amount <= 0) { setNotice("Nhập số tiền nạp là số nguyên lớn hơn 0."); return; }
    if (depositTicket && ["pending", "reported"].includes(depositTicket.status)) {
      setNotice("Đang có phiếu nạp chưa xử lý. Hoàn tất phiếu đó trước khi tạo phiếu mới.");
      return;
    }
    setWalletBusy(true);
    const { data, error } = await supabase.rpc("chogame_request_deposit", { p_amount: amount });
    setWalletBusy(false);
    if (error) { setNotice(error.message); return; }
    const query = new URLSearchParams({
      acc: data.bank_account,
      bank: data.bank_code,
      amount: String(data.amount),
      des: data.transfer_content
    });
    setDepositTicket({
      ...data,
      qr_url: "https://vietqr.app/img?" + query.toString()
    });
    setDepositModalOpen(true);
    setDepositAmount("");
    setNotice(data.provider === "sepay"
      ? "Đã tạo phiếu SePay " + data.request_code + ". Quét QR đúng số tiền và nội dung; SePay sẽ tự xác nhận khi tiền thực vào tài khoản, không cần gửi ảnh biên lai."
      : "Đã tạo phiếu nạp " + data.request_code + ". Quét QR đúng số tiền và giữ nguyên mã chuyển khoản.");
    await loadWallet(user);
  }

  async function closeWalletDeposit(ticket) {
    if (!supabase || !user || !ticket?.id) return;
    if (!window.confirm("Chỉ đóng nếu bạn CHƯA chuyển tiền. Nếu đã chuyển, đừng đóng phiếu: hãy bấm “Đã chuyển khoản” để Admin đối soát. Đóng phiếu sẽ làm mã QR cũ hết hiệu lực.")) return;
    setWalletBusy(true);
    const { error } = await supabase.rpc("chogame_cancel_deposit", { p_deposit_id: ticket.id });
    setWalletBusy(false);
    if (error) { setNotice(error.message); return; }
    setDepositTicket(null);
    setDepositModalOpen(false);
    setDepositAmount(String(ticket.amount || ""));
    setNotice("Đã đóng phiếu cũ. Bạn có thể chỉnh số tiền rồi tạo phiếu QR mới.");
    await loadWallet(user);
  }

  async function reportWalletDeposit(ticket) {
    if (!supabase || !user || !ticket?.id) return;
    const file = depositProofFiles[ticket.id];
    if (!file) { setNotice("Vui lòng tải ảnh biên lai chuyển khoản của bạn trước khi báo đã chuyển."); return; }
    if (!["image/jpeg","image/png","image/webp"].includes(file.type) || file.size > 5*1024*1024) {
      setNotice("Ảnh biên lai phải là JPG, PNG hoặc WEBP và không quá 5 MB."); return;
    }
    if (!window.confirm("XÁC NHẬN NẠP TIỀN\\n\\nBạn xác nhận chính mình đã chuyển đúng số tiền và đúng nội dung QR vào tài khoản CHỢGAME? Ảnh biên lai đã tải lên là giao dịch thật.\\n\\nSau khi xác nhận, phiếu sẽ chuyển sang chờ Admin đối soát. Ví CHỢGAME chỉ được cộng tiền khi Admin kiểm tra và xác nhận đã nhận đủ tiền thực tế. Không xác nhận nếu bạn chưa chuyển khoản.")) return;
    setWalletBusy(true);
    let proofPath = "";
    try {
      const extension = file.type==="image/png"?"png":file.type==="image/webp"?"webp":"jpg";
      const randomPart = window.crypto?.randomUUID?.() || (Date.now()+"-"+Math.random().toString(36).slice(2));
      proofPath = user.id+"/"+ticket.id+"/"+randomPart+"."+extension;
      const {error:uploadError} = await supabase.storage.from("chogame-deposit-proofs").upload(proofPath,file,{
        cacheControl:"3600",contentType:file.type,upsert:false
      });
      if(uploadError) throw uploadError;
      const {error} = await supabase.rpc("chogame_report_deposit_paid",{
        p_deposit_id:ticket.id,p_proof_path:proofPath
      });
      if(error) throw error;
      setDepositProofFiles(current=>{const next={...current};delete next[ticket.id];return next;});
      setDepositTicket(current=>current?.id===ticket.id
        ? {...current,status:"reported",reported_at:new Date().toISOString(),proof_path:proofPath}
        : current);
      setNotice("Đã nhận xác nhận từ người nạp và lưu biên lai. Phiếu đang chờ Admin đối soát tiền thực nhận; ví chưa được cộng.");
      await loadWallet(user);
    } catch(error) {
      if(proofPath) { try { await supabase.storage.from("chogame-deposit-proofs").remove([proofPath]); } catch {} }
      setNotice("Không gửi được biên lai nạp tiền: "+(error?.message||"Lỗi không xác định."));
    } finally { setWalletBusy(false); }
  }

  async function requestWalletWithdrawal(e) {
    e.preventDefault();
    const amount = Number(withdrawalAmount);
    if (!Number.isSafeInteger(amount) || amount <= 0) { setNotice("Nhập số tiền rút là số nguyên lớn hơn 0."); return; }
    if (accountPenalties.some(item => Number(item.outstanding_amount || 0) > 0)) { setNotice("Tài khoản còn phí giao dịch CHỢGAME chưa thanh toán. Vào ví để xử lý trước khi rút tiền."); return; }
    setWalletBusy(true);
    const { data, error } = await supabase.rpc("chogame_request_withdrawal", { p_amount: amount });
    setWalletBusy(false);
    if (error) { setNotice(error.message); return; }
    setWithdrawalAmount("");
    setNotice("Đã tạo yêu cầu rút " + data.request_code + " · " + money(data.amount) + ". Số tiền đã được giữ chờ Admin duyệt.");
    await loadWallet(user);
  }

  async function payAccountPenalties() {
    if (!supabase || !user) return;
    if (!accountPenalties.some(item => Number(item.outstanding_amount || 0) > 0)) {
      setNotice("Tài khoản không còn khoản phí phạt cần thanh toán.");
      return;
    }
    if (!window.confirm("Dùng số dư khả dụng trong ví để thanh toán các khoản phí giao dịch còn thiếu?")) return;
    setWalletBusy(true);
    const { data, error } = await supabase.rpc("chogame_pay_account_penalties");
    setWalletBusy(false);
    if (error) { setNotice("Không thanh toán được phí: " + error.message); return; }
    setNotice("Đã thanh toán " + money(data || 0) + " phí giao dịch từ ví.");
    await loadWallet(user);
  }

  async function loadOrderChat(orderId, adminMode = profile.role === "admin", initialWarning = "") {
    if (!supabase || !user || !orderId) return;
    const isAdminViewer = Boolean(adminMode && profile.role === "admin");
    setOrderChatLoading(true);
    try {
      const [messageResult, warningResult] = await Promise.all([
        isAdminViewer
          ? supabase.rpc("chogame_admin_get_order_messages", { p_order_id: orderId })
          : supabase.from("chogame_order_messages").select("id,order_id,sender_id,body,created_at")
              .eq("order_id", orderId).order("created_at", { ascending: true }).limit(500),
        supabase.from("orders").select("moderation_warning,moderation_warning_at")
          .eq("id", orderId).maybeSingle()
      ]);

      if (messageResult.error) {
        setOrderChatMessages([]);
        setNotice("Không tải được lịch sử chat " + (isAdminViewer ? "Admin" : "đơn hàng") + ": " + messageResult.error.message);
        return;
      }

      setActiveOrderChatId(orderId);
      try {
        window.localStorage.setItem(orderChatStorageKey(user.id), orderId);
      } catch {
        // Continue loading chat even when browser storage is unavailable.
      }
      const rows = Array.isArray(messageResult.data) ? messageResult.data : [];
      setOrderChatMessages(rows);
      setOrderChatWarning(warningResult.data?.moderation_warning || initialWarning || "");

      if (isAdminViewer) {
        const [{ data: blockedRows, error: blockedError }, { data: caseRow }] = await Promise.all([
          supabase.from("chogame_order_message_blocks").select("*")
            .eq("order_id", orderId).order("created_at", { ascending: false }).limit(100),
          supabase.from("chogame_order_moderation_cases").select("*")
            .eq("order_id", orderId).maybeSingle()
        ]);
        if (blockedError) setNotice("Không tải được nhật ký tin nhắn bị chặn: " + blockedError.message);
        setOrderChatBlocks(blockedRows || []);
        setTimeoutDefaultingParty(caseRow?.defaulting_party || "");
      } else {
        setOrderChatBlocks([]);
      }
    } catch (error) {
      setOrderChatMessages([]);
      setNotice("Lỗi khi tải lịch sử chat: " + (error?.message || "Không xác định"));
    } finally {
      setOrderChatLoading(false);
    }
  }

  async function sendOrderChatMessage(order) {
    if (!supabase || !user || !order?.id || !orderChatDraft.trim()) return;
    setOrderChatBusy(true);
    const { data, error } = await supabase.rpc("chogame_send_order_message", {
      p_order_id: order.id,
      p_body: orderChatDraft.trim()
    });
    setOrderChatBusy(false);
    if (error) {
      setNotice("Chưa gửi được tin nhắn: " + error.message);
      return;
    }
    setOrderChatDraft("");
    setNotice(data?.blocked
      ? (data.message || "CHỢGAME đã chặn tin nhắn có dấu hiệu chia sẻ liên hệ ngoài sàn.")
      : "Đã gửi tin nhắn trong chat đơn hàng.");
    await loadOrderChat(order.id, profile.role === "admin", order.moderation_warning);
  }

  async function adminWarnOrder(order) {
    const reason = orderAdminReason.trim();
    if (!supabase || profile.role !== "admin" || !order?.id) return;
    if (reason.length < 5) { setNotice("Nội dung cảnh báo cần ít nhất 5 ký tự."); return; }
    const { error } = await supabase.rpc("chogame_admin_warn_order", {
      p_order_id: order.id,
      p_warning: reason
    });
    if (error) { setNotice("Không gửi được cảnh báo: " + error.message); return; }
    setOrderAdminReason("");
    setNotice("Đã gửi cảnh báo màu vàng cho hai bên và lưu nhật ký Admin.");
    await Promise.all([loadOrderChat(order.id, true), loadAdminData()]);
  }

  async function adminTerminateOrderViolation(order, defaultingParty = violationDefaultingParty) {
    if (!supabase || profile.role !== "admin" || !order?.id) { setNotice("Không có quyền Admin hoặc không xác định được đơn hàng."); return false; }
    if (violationBusy) return false;
    if (!["buyer","seller"].includes(defaultingParty)) { setNotice("Hãy chọn người mua hoặc người bán là bên vi phạm sau khi rà soát tin nhắn."); return false; }
    const reason=orderAdminReason.trim();
    if(reason.length<5){setNotice("Lý do phân xử vi phạm cần ít nhất 5 ký tự.");return false;}
    const escrow=order.escrow||{};
    const gross=Math.round(Number(escrow.gross_amount||order.amount||0));
    const sellerAmount=Math.round(Number(escrow.seller_amount||0));
    const platformFee=Math.round(Number(escrow.commission_amount||Math.max(0,gross-sellerAmount)));
    const outcomeText=defaultingParty==="seller"
      ? "XÁC ĐỊNH NGƯỜI BÁN VI PHẠM. Hoàn đủ 100% "+money(gross)+" cho người mua. Người bán chịu khoản phạt riêng 5% giá trị đơn ("+money(Math.round(gross*0.05))+") nộp cho CHỢGAME; thu từ số dư khả dụng, phần thiếu ghi nhận công nợ. Khoản phạt không được trừ vào tiền hoàn của người mua; gỡ tin đăng."
      : "XÁC ĐỊNH NGƯỜI MUA VI PHẠM. Chuyển "+money(sellerAmount)+" cho người bán; sàn giữ "+money(platformFee)+" phí sàn theo đơn.";
    if(!window.confirm("CÔNG BỐ KẾT QUẢ PHÂN XỬ ĐƠN "+(order.order_code||order.id)+"?\n\n"+outcomeText+"\n\nLý do: "+reason+"\n\nChỉ tiếp tục khi đã kiểm tra hội thoại và bằng chứng."))return false;
    setViolationBusy(true);
    try{
      const {data,error}=await supabase.rpc("chogame_admin_terminate_order_violation",{p_order_id:order.id,p_reason:reason,p_defaulting_party:defaultingParty});
      if(error)throw error;
      const result=Array.isArray(data)?data[0]:data;
      setOrderAdminReason("");setViolationDefaultingParty("");
      setNotice(defaultingParty==="seller"
        ?"Đã phân xử: người thắng được hoàn đủ 100%; khoản phạt riêng 5% nộp cho CHỢGAME là "+money(result?.seller_penalty||Math.round(gross*0.05))+". Hệ thống thu từ số dư khả dụng, phần thiếu ghi nhận công nợ."
        :"Đã công bố: người bán nhận "+money(result?.seller_amount??sellerAmount)+" sau khi sàn giữ phí "+money(result?.platform_fee??platformFee)+".");
      await Promise.all([loadAdminData(),loadProducts(),loadOrders(user),loadWallet(user)]);
      setSelectedAdminOrder({...order,escrow:{...escrow,status:defaultingParty==="seller"?"awaiting_admin_refund":"awaiting_admin_release"}});return true;
    }catch(error){console.error("CHOGAME violation adjudication failed:",error);setNotice("Không thể công bố kết quả vi phạm: "+(error?.message||"Lỗi không xác định."));return false;}
    finally{setViolationBusy(false);}
  }

  async function adminResolveOrderTimeout(order, defaultingParty = timeoutDefaultingParty) {
    const reason=timeoutAdminReason.trim();
    if(!supabase||profile.role!=="admin"||!order?.id)return false;
    if(order.escrow?.status!=="disputed"){setNotice("Đơn chưa được chuyển sang hàng chờ phân xử quá hạn.");return false;}
    if(!order.handover_deadline_at||new Date(order.handover_deadline_at).getTime()>Date.now()){setNotice("Đơn chưa hết thời hạn bàn giao 24 giờ.");return false;}
    if(order.escrow?.buyer_confirmed&&order.escrow?.seller_confirmed){setNotice("Cả hai bên đã xác nhận. Hãy dùng chức năng quyết toán thông thường.");return false;}
    if(!["buyer","seller"].includes(defaultingParty)){setNotice("Hãy chọn bên chịu trách nhiệm sau khi xem xét hội thoại.");return false;}
    if(defaultingParty==="seller"&&order.escrow?.seller_confirmed){setNotice("Người bán đã xác nhận; không thể chọn người bán là bên chưa xác nhận.");return false;}
    if(defaultingParty==="buyer"&&order.escrow?.buyer_confirmed){setNotice("Người mua đã xác nhận; không thể chọn người mua là bên chưa xác nhận.");return false;}
    if(reason.length<10){setNotice("Cần ghi căn cứ xử lý ít nhất 10 ký tự.");return false;}
    const gross=Math.round(Number(order.escrow?.gross_amount||order.amount||0));
    const penalty=Math.round(gross*0.05);
    const sellerAmount=Math.round(Number(order.escrow?.seller_amount||0));
    const platformFee=Math.round(Number(order.escrow?.commission_amount||Math.max(0,gross-sellerAmount)));
    const outcomeText=defaultingParty==="seller"
      ?"Hoàn 100% "+money(gross)+" cho người mua. Phạt người bán "+money(penalty)+" (5% giá trị đơn), chỉ thu từ số dư khả dụng; thiếu thì ghi nhận công nợ."
      :"Người bán nhận "+money(sellerAmount)+" sau phí sàn "+money(platformFee)+". Người mua bị phạt thêm "+money(penalty)+" (5% giá trị đơn), khấu trừ từ số dư khả dụng; thiếu thì ghi nhận công nợ.";
    if(!window.confirm("CÔNG BỐ KẾT QUẢ PHÂN XỬ QUÁ HẠN "+(order.order_code||order.id)+"?\n\n"+outcomeText+"\n\nLý do: "+reason))return false;
    setEscrowActionBusy(true);
    try{
      const {data,error}=await supabase.rpc("chogame_admin_resolve_expired_order",{p_order_id:order.id,p_resolution:defaultingParty,p_note:reason});
      if(error)throw error;
      const result=Array.isArray(data)?data[0]:data;
      setTimeoutAdminReason("");setTimeoutDefaultingParty("");
      setNotice(defaultingParty==="seller"
        ?"Đã phân xử quá hạn: chờ sàn chuyển hoàn "+money(result?.refund_amount??gross)+" cho người mua; ghi nhận phạt người bán "+money(result?.penalty_amount??penalty)+"."
        :"Đã xử lý quá hạn: người bán nhận "+money(result?.seller_amount??sellerAmount)+"; ghi nhận phạt người mua "+money(result?.penalty_amount??penalty)+".");
      await Promise.all([loadOrderChat(order.id,true),loadAdminData(),loadOrders(user),loadWallet(user),loadProducts()]);
      setSelectedAdminOrder({...order,escrow:{...order.escrow,status:defaultingParty==="seller"?"awaiting_admin_refund":"awaiting_admin_release"}});return true;
    }catch(error){console.error("CHOGAME timeout adjudication failed:",error);setNotice("Không xử lý được đơn quá hạn: "+(error?.message||"Lỗi không xác định."));return false;}
    finally{setEscrowActionBusy(false);}
  }

  useEffect(() => {
    if (!user || isAdminRoute || !authReady || !profileReady || !orders.length || activeOrderChatId) return;
    if (restoredOrderChatUserRef.current === user.id) return;

    let savedOrderId = "";
    try {
      savedOrderId = window.localStorage.getItem(orderChatStorageKey(user.id)) || "";
    } catch {
      // If storage is blocked, continue with the newest active order below.
    }

    const activeEscrowStatuses = ["held", "awaiting_admin_release", "awaiting_admin_refund", "disputed"];
    const savedOrder = (savedOrderId && orders.find(order =>
      order.id === savedOrderId || order.escrow?.id === savedOrderId
    )) || orders.find(order => activeEscrowStatuses.includes(order.escrow?.status));

    restoredOrderChatUserRef.current = user.id;
    if (!savedOrder) return;

    // Restore the last opened order after F5. If this browser has no saved
    // selection yet, automatically open the newest order still in escrow.
    setTab("orders");
    loadOrderChat(savedOrder.id, false, savedOrder.moderation_warning || "");
  }, [user?.id, isAdminRoute, authReady, profileReady, orders, activeOrderChatId]);

  useEffect(() => {
    const timer = window.setInterval(() => setClockNow(Date.now()), 60000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    const messageList = orderChatMessagesRef.current;
    if (messageList) messageList.scrollTop = messageList.scrollHeight;
  }, [activeOrderChatId, orderChatMessages.length]);

  useEffect(() => {
    if (!activeOrderChatId || !user || !supabase) return;
    const refreshActiveOrder = async () => {
      loadOrderChat(activeOrderChatId, profile.role === "admin");
      if (profile.role !== "admin") {
        const [{ data: escrow }, { data: orderStatus }] = await Promise.all([
          supabase.from("order_escrows").select("*").eq("order_id", activeOrderChatId).maybeSingle(),
          supabase.from("orders").select("status").eq("id", activeOrderChatId).maybeSingle()
        ]);
        if (escrow) {
          setOrders(current => current.map(order => order.id === activeOrderChatId
            ? { ...order, escrow, status: orderStatus?.status || order.status }
            : order));
        }
      }
    };
    const timer = window.setInterval(refreshActiveOrder, 5000);
    return () => window.clearInterval(timer);
  }, [activeOrderChatId, user?.id, profile.role]);

  useEffect(() => {
    if (!supabase || !user || !isAdminRoute || profile.role !== "admin" || adminSection !== "auctions") return undefined;
    const timer = window.setInterval(() => loadAdminAuctions(), 10000);
    return () => window.clearInterval(timer);
  }, [user?.id, isAdminRoute, profile.role, adminSection]);

  useEffect(() => {
    if (!supabase || !user || isAdminRoute || currentTab !== "account" || accountSection !== "wallet") return undefined;
    const timer = window.setInterval(() => loadWallet(user), 8000);
    return () => window.clearInterval(timer);
  }, [user?.id, isAdminRoute, currentTab, accountSection, depositTicket?.id, depositTicket?.status]);

  useEffect(() => {
    if (!supabase || !user || isAdminRoute || tab !== "orders") return undefined;
    const timer = window.setInterval(() => loadOrders(user), 10000);
    return () => window.clearInterval(timer);
  }, [user?.id, isAdminRoute, tab]);

  useEffect(() => {
    if (!user || isAdminRoute || !profileReady || !orders.length) return;

    // Establish a baseline on page load. Historical completed orders must never
    // open a "success" popup just because the member visits the website.
    if (handoverStateRef.current.userId !== user.id) {
      handoverStateRef.current = { userId: user.id, initialized: false, states: new Map() };
    }

    const previous = handoverStateRef.current.states;
    const next = new Map();
    for (const order of orders) {
      next.set(order.id, {
        escrowStatus: order.escrow?.status || "",
        listingType: order.product?.listing_type || "",
        createdAt: order.created_at || null
      });
    }

    if (!handoverStateRef.current.initialized) {
      handoverStateRef.current.states = next;
      handoverStateRef.current.initialized = true;
      return;
    }

    let winnerNotice = null;
    let successNotice = null;
    for (const order of orders) {
      const before = previous.get(order.id);
      const after = next.get(order.id);
      if (!after) continue;

      // A new auction order only triggers when it appears during this active
      // session, not when old orders are loaded on first visit.
      if (!before && order.buyer_id === user.id
          && after.listingType === "auction" && after.escrowStatus === "held") {
        winnerNotice = order;
        break;
      }

      if (!before) continue;
      if (before.escrowStatus === "awaiting_admin_release"
          && after.escrowStatus === "released") {
        successNotice = { type: "completed", order };
        break;
      }
      if (before.escrowStatus === "held"
          && after.escrowStatus === "awaiting_admin_release") {
        successNotice = { type: "awaiting", order };
        break;
      }
    }

    handoverStateRef.current.states = next;
    if (winnerNotice) {
      setTab("orders");
      setAuctionWinnerNotice(winnerNotice);
      loadOrderChat(winnerNotice.id, false, winnerNotice.moderation_warning || "");
    } else if (successNotice) {
      setHandoverSuccessNotice(successNotice);
    }
  }, [orders, user?.id, isAdminRoute, profileReady]);

  async function confirmOrderHandover(order) {
    const isBuyer = order?.buyer_id === user?.id;
    const isAuction = order?.product?.listing_type === "auction";
    const confirmationText = isBuyer
      ? (isAuction
        ? "CẢNH BÁO RỦI RO ĐẤU GIÁ\n\nBạn chỉ xác nhận khi đã đăng nhập được và kiểm soát đúng tài khoản, thông tin khớp với tin đăng. Nếu thông tin sai hoặc có lỗi tồn tại trước bàn giao, KHÔNG xác nhận; hãy báo trong chat và gửi bằng chứng trong 24 giờ. Nếu Admin xác minh người bán cung cấp sai thông tin, tiền trúng đấu giá được hoàn lại 100% cho bạn.\n\nKhi bạn bấm xác nhận đã kiểm soát tài khoản, bạn xác nhận tài khoản đúng như mô tả tại thời điểm bàn giao và tự chịu trách nhiệm với rủi ro phát sinh sau đó do việc sử dụng, thay đổi hoặc để lộ thông tin từ phía bạn (trừ gian lận có trước của người bán được chứng minh).\n\nBạn có chắc chắn xác nhận đơn " + (order.order_code || order.code) + "?"
        : "Bạn xác nhận đã đăng nhập và nhận được đúng tài khoản game của đơn " + (order.order_code || order.code) + "?")
      : (isAuction
        ? "Bạn xác nhận đã cung cấp đúng thông tin đăng nhập, quyền truy cập và hướng dẫn cho người thắng đấu giá của đơn " + (order.order_code || order.code) + "? Bạn chịu trách nhiệm nếu thông tin đăng không đúng hoặc đã bị thay đổi/thu hồi trước khi người thắng xác nhận."
        : "Bạn xác nhận đã bàn giao đầy đủ tài khoản game cho người mua của đơn " + (order.order_code || order.code) + "?");
    if (!window.confirm(confirmationText + "\n\nCHỢGAME tiếp tục tạm giữ tiền trong thời gian kiểm tra; chỉ xác nhận khi nội dung trên đúng với thực tế.")) return;
    setWalletBusy(true);
    const { data, error } = await supabase.rpc("chogame_confirm_order_handover", { p_order_id: order.id });
    setWalletBusy(false);
    if (error) { setNotice(error.message); return; }
    setNotice(data === "awaiting_admin_release"
      ? "CẢ HAI BÊN ĐÃ XÁC NHẬN BÀN GIAO. Đơn chuyển sang CHỢGAME tạm giữ, chờ Admin chuyển tiền cho người bán."
      : "Đã ghi nhận xác nhận của bạn. Hệ thống đang chờ phía còn lại xác nhận bàn giao.");
    await Promise.all([loadOrders(user), loadWallet(user)]);
  }

  useEffect(() => {
    // Supabase can redirect back with OAuth errors in the query string.
    // Clean the URL and keep the SPA usable instead of leaving a black/error page.
    const callbackUrl = new URL(window.location.href);
    const oauthError = callbackUrl.searchParams.get("error");
    const oauthErrorCode = callbackUrl.searchParams.get("error_code");
    const oauthErrorDescription = callbackUrl.searchParams.get("error_description");
    if (oauthError || oauthErrorCode || oauthErrorDescription) {
      callbackUrl.searchParams.delete("error");
      callbackUrl.searchParams.delete("error_code");
      callbackUrl.searchParams.delete("error_description");
      window.history.replaceState(
        {},
        document.title,
        callbackUrl.pathname + callbackUrl.search + callbackUrl.hash
      );
      clearGoogleOAuthLock();
      setBusy(false);
      setAuthOpen(false);
      setNotice(
        oauthErrorCode === "bad_oauth_state"
          ? "Phiên đăng nhập Google đã hết hạn hoặc bị mở ở nhiều tab. Hãy đăng nhập lại một lần và không bấm nút đăng nhập liên tục."
          : "Đăng nhập Google chưa hoàn tất" + (oauthErrorDescription ? ": " + oauthErrorDescription.replace(/\+/g, " ") : ". Vui lòng thử lại.")
      );
    }
  }, []);

  useEffect(() => {
    if (!supabase || !Capacitor.isNativePlatform()) return;

    let cancelled = false;
    let appUrlListener;

    const handleNativeAuthCallback = async callbackUrl => {
      if (!callbackUrl || !callbackUrl.startsWith(NATIVE_AUTH_REDIRECT_URL)) return;
      if (nativeOAuthHandledRef.current.has(callbackUrl)) return;
      nativeOAuthHandledRef.current.add(callbackUrl);

      try {
        await Browser.close().catch(() => {});
        const parsedUrl = new URL(callbackUrl);
        const authError = parsedUrl.searchParams.get("error_description")
          || parsedUrl.searchParams.get("error");
        if (authError) throw new Error(authError.replace(/\+/g, " "));

        const code = parsedUrl.searchParams.get("code");
        if (code) {
          const { error } = await supabase.auth.exchangeCodeForSession(code);
          if (error) throw error;
        } else {
          const hashParams = new URLSearchParams(parsedUrl.hash.replace(/^#/, ""));
          const accessToken = hashParams.get("access_token");
          const refreshToken = hashParams.get("refresh_token");
          if (!accessToken || !refreshToken) {
            throw new Error("Không nhận được mã đăng nhập từ Google. Hãy thử đăng nhập lại.");
          }
          const { error } = await supabase.auth.setSession({
            access_token: accessToken,
            refresh_token: refreshToken
          });
          if (error) throw error;
        }

        if (cancelled) return;
        clearGoogleOAuthLock();
        oauthStartingRef.current = false;
        setBusy(false);
        setAuthOpen(false);
        setNotice("Đăng nhập Google thành công.");
      } catch (error) {
        nativeOAuthHandledRef.current.delete(callbackUrl);
        if (cancelled) return;
        clearGoogleOAuthLock();
        oauthStartingRef.current = false;
        setBusy(false);
        setNotice("Không hoàn tất được đăng nhập trên ứng dụng: " + (error?.message || "Vui lòng thử lại."));
      }
    };

    const registerNativeDeepLink = async () => {
      try {
        const listener = await NativeApp.addListener("appUrlOpen", ({ url }) => {
          void handleNativeAuthCallback(url);
        });
        if (cancelled) {
          await listener.remove();
        } else {
          appUrlListener = listener;
        }

        const launch = await NativeApp.getLaunchUrl();
        if (launch?.url) await handleNativeAuthCallback(launch.url);
      } catch (error) {
        if (!cancelled) {
          setNotice("Không khởi tạo được liên kết đăng nhập trên ứng dụng: " + (error?.message || "Lỗi không xác định."));
        }
      }
    };

    void registerNativeDeepLink();
    return () => {
      cancelled = true;
      void appUrlListener?.remove();
    };
  }, []);

  useEffect(() => {
    if (!supabase) {
      setAuthReady(true);
      setProfileReady(true);
      return;
    }

    let alive = true;

    const initializeAuth = async () => {
      try {
        const { data, error } = await supabase.auth.getSession();
        if (error) throw error;
        if (!alive) return;

        const currentUser = data.session?.user || null;
        setUser(currentUser);

        if (currentUser) {
          setProfileReady(false);
          await Promise.all([
            loadProfile(currentUser),
            loadOrders(currentUser),
            loadWallet(currentUser)
          ]);
        } else {
          setProfileReady(true);
        }
      } catch (error) {
        if (alive) setNotice("Không kiểm tra được phiên đăng nhập: " + error.message);
      } finally {
        if (alive) setAuthReady(true);
      }
    };

    const {
      data: { subscription }
    } = supabase.auth.onAuthStateChange((event, session) => {
      const currentUser = session?.user || null;
      setUser(currentUser);
      setAuthReady(true);

      // INITIAL_SESSION is loaded by initializeAuth below. Do not issue
      // Supabase queries from inside this callback: Auth can deadlock.
      if (event === "INITIAL_SESSION" || event === "TOKEN_REFRESHED") return;

      if (currentUser) {
        clearGoogleOAuthLock();
        setProfileReady(false);
        window.setTimeout(() => {
          if (!alive) return;
          Promise.all([
            loadProfile(currentUser),
            loadOrders(currentUser),
            loadWallet(currentUser)
          ]).catch(error => setNotice("Không tải được dữ liệu tài khoản: " + error.message));
        }, 0);
      } else {
        setOrders([]);
        setWallet({ available_balance: 0, held_balance: 0, withdrawal_pending_balance: 0 });
        setWalletLedger([]);
        setDepositRequests([]);
        setWithdrawalRequests([]);
        setProfile({
          full_name: "",
          phone: "",
          zalo_phone: "",
          bank_name: "",
          bank_account: "",
          bank_holder: "",
          role: "user"
        });
        setProfileReady(true);
        clearGoogleOAuthLock();
      }
    });

    initializeAuth();

    return () => {
      alive = false;
      subscription.unsubscribe();
    };
  }, [loadProfile, loadOrders]);

  useEffect(() => {
    loadProducts();
  }, [loadProducts]);

  useEffect(() => {
    if (!hasActiveAuctions) return undefined;
    const timer = window.setInterval(() => setAuctionClockNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [hasActiveAuctions]);

  useEffect(() => {
    if (!hasAuctionListings || !supabase) return undefined;
    let active = true;
    const refreshAuctions = async () => {
      const { data, error } = await supabase.rpc("chogame_list_auction_summaries");
      if (!active || error) return;
      const expired = (data || []).some(row => row.auction_status === "active" && row.ends_at
        && new Date(row.ends_at).getTime() <= Date.now());
      if (expired) {
        const { data: closedCount, error: closeError } = await supabase.rpc("chogame_finalize_expired_auctions");
        if (!active || closeError) return;
        await loadProducts();
        if (user) await Promise.all([loadOrders(user), loadWallet(user)]);
        if (Number(closedCount || 0) > 0) setNotice("Phiên đấu giá đã kết thúc. Đơn hàng của người thắng đã chuyển sang mục Đơn hàng để bàn giao.");
        return;
      }
      const auctionMap = new Map((data || []).map(row => [row.product_id, row]));
      setProducts(current => {
        let changed = false;
        const next = current.map(product => {
          const auction = auctionMap.get(product.id) || null;
          const old = product.auction || null;
          if (old?.current_price === auction?.current_price && old?.bid_count === auction?.bid_count
            && old?.ends_at === auction?.ends_at && old?.auction_status === auction?.auction_status
            && old?.leading_bidder === auction?.leading_bidder) return product;
          changed = true;
          return {...product,auction};
        });
        return changed ? next : current;
      });
      setSelectedPurchaseProduct(current => {
        if (!current) return current;
        const auction = auctionMap.get(current.id);
        return auction ? {...current,auction} : current;
      });
    };
    refreshAuctions();
    const timer = window.setInterval(refreshAuctions, 2500);
    return () => { active = false; window.clearInterval(timer); };
  }, [hasAuctionListings, user?.id]);

  function signIn() {
    if (!supabase) {
      setNotice("Chưa kết nối Supabase. Kiểm tra cấu hình Vercel.");
      return;
    }

    setAuthOpen(true);
  }

  async function signInWithGoogle() {
    if (!supabase) {
      setNotice("CHỢGAME chưa kết nối Supabase. Kiểm tra cấu hình website.");
      return;
    }
    if (oauthStartingRef.current) return;

    const now = Date.now();
    try {
      const pendingUntil = Number(window.localStorage.getItem(GOOGLE_OAUTH_LOCK_KEY) || 0);
      if (pendingUntil > now) {
        setNotice("Đang có một phiên đăng nhập Google được mở. Hoàn tất hoặc đóng tab đăng nhập đó rồi thử lại.");
        return;
      }
      window.localStorage.setItem(GOOGLE_OAUTH_LOCK_KEY, String(now + 5 * 60 * 1000));
    } catch {
      // Private browsing may restrict localStorage; the in-memory guard still applies.
    }

    oauthStartingRef.current = true;
    setBusy(true);
    try {
      const isNativeApp = Capacitor.isNativePlatform();
      const { data, error } = await supabase.auth.signInWithOAuth({
        provider: "google",
        options: {
          redirectTo: isNativeApp
            ? NATIVE_AUTH_REDIRECT_URL
            : window.location.origin + (isAdminRoute ? "/admin" : "/"),
          skipBrowserRedirect: isNativeApp,
          queryParams: { prompt: "select_account" }
        }
      });
      if (error) throw error;
      if (isNativeApp) {
        if (!data?.url) throw new Error("Supabase không trả về đường dẫn đăng nhập Google.");
        await Browser.open({ url: data.url });
      }
    } catch (error) {
      clearGoogleOAuthLock();
      oauthStartingRef.current = false;
      setBusy(false);
      setNotice("Không mở được đăng nhập Google: " + error.message + ". Vui lòng thử lại; nếu còn lỗi hãy kiểm tra cấu hình Google Provider và URL chuyển hướng Supabase.");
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
    if (accountPenalties.some(item => Number(item.outstanding_amount || 0) > 0)) {
      setNotice("Tài khoản đang có khoản phạt CHỢGAME chưa thanh toán. Vui lòng thanh toán hết trước khi đăng tin mới.");
      return;
    }

    const listingPrice = Number(form.price);
    if (!Number.isSafeInteger(listingPrice) || listingPrice < MIN_LISTING_PRICE) {
      setNotice("Giá đăng bán tối thiểu là 50.000 VNĐ.");
      return;
    }
    if (form.listingType === "auction") {
      const increment = Number(form.auctionMinIncrement);
      const countdown = Number(form.auctionCountdownMinutes);
      if (!Number.isSafeInteger(increment) || increment < 1000) {
        setNotice("Bước giá tối thiểu của phiên đấu giá là 1.000 VNĐ."); return;
      }
      if (![5,10,15,30].includes(countdown)) {
        setNotice("Thời gian đếm ngược mỗi lượt không hợp lệ."); return;
      }
    }

    if (
      !form.game.trim() ||
      !form.description.trim() ||
      !form.loginName.trim() ||
      !form.loginPassword
    ) {
      setNotice("Vui lòng nhập đủ tên game, mô tả, tên đăng nhập game và mật khẩu.");
      return;
    }

    if (form.images.length < 5 || form.images.length > 10) {
      setNotice("Vui lòng chọn từ 5 đến 10 ảnh.");
      return;
    }

    const allowedImageTypes = new Set(["image/jpeg", "image/png", "image/webp"]);
    if (form.images.some(file => !allowedImageTypes.has(file.type))) {
      setNotice("Ảnh chỉ được dùng định dạng JPG, PNG hoặc WEBP.");
      return;
    }
    if (form.images.some(file => file.size > 10 * 1024 * 1024)) {
      setNotice("Mỗi ảnh không được vượt quá 10 MB.");
      return;
    }

    setAgreed(false);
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
    const paths = [];

    const { data: unpaidPenalties, error: penaltyCheckError } = await supabase
      .from("chogame_account_penalties")
      .select("id,outstanding_amount")
      .eq("user_id", user.id)
      .gt("outstanding_amount", 0);
    if (penaltyCheckError) {
      setBusy(false);
      setNotice("Không thể kiểm tra khoản phạt còn thiếu. Vui lòng thử lại: " + penaltyCheckError.message);
      return;
    }
    if (unpaidPenalties?.length) {
      setBusy(false);
      setNotice("Tài khoản còn khoản phạt CHỢGAME chưa thanh toán. Thanh toán hết trước khi đăng tin mới.");
      return;
    }

    try {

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
        seller_id: user.id,
        game_name: form.game.trim(),
        description: form.description.trim(),
        price: Number(form.price),
        listing_type: form.listingType,
        auction_min_increment: form.listingType === "auction" ? Number(form.auctionMinIncrement) : null,
        auction_countdown_minutes: form.listingType === "auction" ? Number(form.auctionCountdownMinutes) : null,
        image_urls: paths,
        status: "pending"
      };

      const { data: createdProduct, error } = await supabase
        .from("products")
        .insert(payload)
        .select("id,product_code")
        .single();

      if (error) {
        const message = error.message || "";
        if (message.includes("Không được đăng sản phẩm thay cho tài khoản khác") || message.includes("row-level security")) {
          throw new Error("Tài khoản đang đăng nhập không khớp với người bán của tin đăng. Hãy kiểm tra Gmail ở góc trên; mỗi người chỉ đăng sản phẩm dưới chính Gmail của mình.");
        }
        throw new Error("Gửi sản phẩm lỗi: " + message);
      }

      const { error: credentialsError } = await supabase.rpc("chogame_set_product_credentials", {
        p_product_id: createdProduct.id,
        p_login_name: form.loginName.trim(),
        p_login_password: form.loginPassword,
        p_delivery_note: form.deliveryNote.trim() || null
      });
      if (credentialsError) {
        await supabase.rpc("chogame_seller_delete_product", { p_product_id: createdProduct.id }).catch(() => {});
        throw new Error("Không lưu được tên đăng nhập/mật khẩu an toàn: " + credentialsError.message);
      }

      setShowPolicy(false);
      setForm({
        game: "",
        description: "",
        price: "",
        listingType: "fixed",
        auctionMinIncrement: "10000",
        auctionCountdownMinutes: "10",
        loginName: "",
        loginPassword: "",
        deliveryNote: "",
        images: []
      });
      setAgreed(false);
      setAccountSection("listings");
      setMyProductsFilter("pending");
      setTab("account");
      await Promise.all([loadMyProducts(), loadProducts()]);
      setNotice(`Đã đăng ${createdProduct?.product_code || "sản phẩm"} thành công. Tin đang ở mục Tài khoản → Sản phẩm của tôi → Đang chờ duyệt.`);
    } catch (error) {
      if (paths.length) {
        await supabase.storage.from("product-images").remove(paths).catch(() => {});
      }
      setNotice(error.message || "Có lỗi khi gửi sản phẩm.");
    } finally {
      setBusy(false);
    }
  }

  async function openPurchaseProduct(product) {
    if (!product) return;
    setSelectedPurchaseImageIndex(0);
    setPurchasePolicyAgreed(false);
    setSelectedPurchaseProduct(product);
    if (product.listing_type === "auction") {
      const auction = product.auction;
      const nextBid = auction?.bid_count
        ? Number(auction.current_price) + Number(auction.min_increment)
        : Number(auction?.starting_price || product.price);
      setAuctionBidAmount(String(nextBid));
      await loadAuctionBidHistory(product.id);
    } else { setAuctionBidHistory([]); setAuctionBidAmount(""); }
    if (user) await loadWallet(user);
  }

  async function loadAuctionBidHistory(productId) {
    if (!supabase || !productId) return;
    setAuctionBidHistoryLoading(true);
    const { data, error } = await supabase.rpc("chogame_get_auction_bid_history", {p_product_id:productId});
    setAuctionBidHistoryLoading(false);
    if (!error) setAuctionBidHistory(data || []);
  }

  async function placeAuctionBid(product) {
    if (!user) { setNotice("Đăng nhập trước khi tham gia đấu giá."); return; }
    if (!supabase || !product?.id || !product.auction) { setNotice("Không tải được thông tin phiên đấu giá. Vui lòng tải lại trang."); return; }
    if (accountPenalties.some(item => Number(item.outstanding_amount || 0) > 0)) { setNotice("Tài khoản còn khoản phạt CHỢGAME chưa thanh toán. Vui lòng xử lý trước khi đấu giá."); return; }
    if (product.seller_id === user.id) { setNotice("Không thể tự đấu giá sản phẩm của mình."); return; }
    if (!purchasePolicyAgreed) { setNotice("Vui lòng đọc và đồng ý chính sách đấu giá trước khi đặt giá."); return; }
    const auction = product.auction;
    const amount = Number(auctionBidAmount);
    const minimum = auction.bid_count ? Number(auction.current_price)+Number(auction.min_increment) : Number(auction.starting_price);
    if (!Number.isSafeInteger(amount) || amount < minimum) { setNotice("Mức đấu giá phải từ "+money(minimum)+" trở lên."); return; }
    if (Number(wallet.available_balance || 0) < amount) { setNotice("SỐ DƯ VÍ KHÔNG ĐỦ. Mức đấu giá này vượt quá số tiền khả dụng trong ví; hãy nạp thêm trước khi trả giá."); return; }
    setAuctionBidBusy(true);
    const { data, error } = await supabase.rpc("chogame_place_auction_bid",{p_product_id:product.id,p_amount:amount});
    setAuctionBidBusy(false);
    if (error) {
      setNotice(error.message?.includes("Số dư khả dụng")
        ? "SỐ DƯ VÍ KHÔNG ĐỦ để giữ mức đấu giá này. Vui lòng nạp thêm tiền vào ví rồi thử lại."
        : "Không đặt được giá: " + error.message);
      await Promise.all([loadProducts(),loadWallet(user)]);
      return;
    }
    setAuctionBidAmount(String(Number(data?.current_price||amount)+Number(auction.min_increment||0)));
    await Promise.all([loadProducts(),loadWallet(user),loadAuctionBidHistory(product.id)]);
    setNotice("Đã đặt giá "+money(amount)+" thành công. Số tiền này đang được tạm giữ trong ví; nếu bị trả giá cao hơn, tiền sẽ được hoàn lại số dư khả dụng.");
  }

  async function createOrder(product) {
    if (!user) { setNotice("Đăng nhập trước khi đặt mua."); return; }
    if (accountPenalties.some(item => Number(item.outstanding_amount || 0) > 0)) {
      setNotice("Tài khoản đang có khoản phạt CHỢGAME chưa thanh toán. Vào Ví để thanh toán trước khi mua hàng.");
      return;
    }
    if (String(product.id).startsWith("demo-")) { setNotice("Đây là sản phẩm minh họa, chưa thể tạo đơn thật."); return; }
    if (!supabase) { setNotice("Chưa kết nối cơ sở dữ liệu."); return; }
    setBusy(true);
    const key = (window.crypto && window.crypto.randomUUID)
      ? window.crypto.randomUUID()
      : "cg-" + user.id + "-" + Date.now();
    const { data, error } = await supabase.rpc("chogame_purchase_product", {
      p_product_id: product.id,
      p_idempotency_key: key
    });
    setBusy(false);
    if (error) {
      const message = error.message || "Lỗi chưa xác định.";
      if (message.includes("Số dư không đủ")) {
        setNotice("Chưa thanh toán được vì số dư ví không đủ. Vào Tài khoản → Ví & nạp/rút, tạo phiếu nạp QR, chuyển khoản đúng mã và chờ Admin xác nhận cộng tiền rồi thử lại.");
      } else if (message.includes("Không thể tự mua sản phẩm của mình")) {
        setNotice("Đây là sản phẩm do Gmail hiện tại đăng bán. Bạn cần dùng một tài khoản khác để mua; CHỢGAME không cho phép tự mua sản phẩm của mình.");
      } else {
        setNotice("Thanh toán chưa thành công: " + message);
      }
      return;
    }
    setSelectedPurchaseProduct(null);
    setPurchasePolicyAgreed(false);
    setNotice("Thanh toán thành công! Người bán đã được báo. Hai bên trao đổi trong Chat riêng của đơn hàng; thông tin liên hệ cá nhân được ẩn.");
    const [freshOrders] = await Promise.all([loadOrders(user), loadWallet(user)]);
    setTab("orders");
    const recentPaidOrder = (freshOrders || []).find(order =>
      order.buyer_id === user.id && order.escrow?.status === "held"
      && Date.now() - new Date(order.created_at).getTime() < 2 * 60 * 1000
    );
    if (recentPaidOrder) loadOrderChat(recentPaidOrder.id, false, recentPaidOrder.moderation_warning || "");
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
      .select("id,product_code,game_name,description,price,status,rejection_reason,created_at,deleted_at,deletion_reason,image_urls,listing_type,auction_min_increment,auction_countdown_minutes")
      .eq("seller_id", user.id).order("created_at", { ascending: false });
    if (error) setNotice("Không tải được sản phẩm của bạn: " + error.message);
    else {
      const { data: auctionRows } = await supabase.rpc("chogame_list_auction_summaries");
      const auctionMap = new Map((auctionRows || []).map(row => [row.product_id,row]));
      setMyProducts((data || []).filter(item => ["approved","pending","sold","completed","removed","hidden","rejected"].includes(item.status))
        .map(item => ({...item,auction:auctionMap.get(item.id)||null})));
    }
    setMyProductsLoading(false);
  }

  async function deleteMyProduct(item) {
    if (!supabase || !user || !item?.id) return;
    if (!window.confirm("Xóa tin " + (item.product_code || item.game_name) + " khỏi gian hàng? Tin sẽ không còn hiển thị trên sàn.")) return;
    const { error } = await supabase.rpc("chogame_seller_delete_product", { p_product_id: item.id });
    if (error) { setNotice("Không thể xóa tin: " + error.message); return; }
    setNotice("Đã xóa tin khỏi gian hàng.");
    await Promise.all([loadMyProducts(), loadProducts()]);
  }

  async function openEditProduct(item) {
    if (!supabase || !item?.id) return;
    setBusy(true);
    const { data, error } = await supabase.rpc("chogame_get_product_credentials", { p_product_id: item.id });
    setBusy(false);
    if (error) {
      setNotice("Không tải được thông tin đăng nhập của sản phẩm: " + error.message);
      return;
    }
    const credentials = data?.[0] || {};
    setEditingProduct({
      ...item,
      price: String(item.price),
      original_price: Number(item.price),
      login_name: credentials.login_name || "",
      login_password: credentials.login_password || "",
      delivery_note: credentials.delivery_note || ""
    });
  }

  async function openAdminProduct(item) {
    if (!supabase || !item?.id) return;
    setSelectedAdminProduct({ ...item, credentialsLoading: true });
    const { data, error } = await supabase.rpc("chogame_get_product_credentials", { p_product_id: item.id });
    setSelectedAdminProduct(current => current?.id === item.id
      ? { ...current, credentials: data?.[0] || null, credentialsLoading: false }
      : current);
    if (error) setNotice("Không tải được thông tin đăng nhập để kiểm duyệt: " + error.message);
  }

  async function openCompletedProduct(item) {
    if (!supabase || !item?.product_id) return;
    setSelectedCompletedProduct({ ...item, credentialsLoading: true });
    const { data, error } = await supabase.rpc("chogame_get_product_credentials", { p_product_id: item.product_id });
    setSelectedCompletedProduct(current => current?.order_id === item.order_id
      ? { ...current, credentials: data?.[0] || null, credentialsLoading: false }
      : current);
    if (error) setNotice("Không tải được thông tin đăng nhập trong kho hoàn tất: " + error.message);
  }

  async function saveProductEdit() {
    if (!supabase || !user || !editingProduct) return;
    const price = Number(editingProduct.price);
    if (!Number.isSafeInteger(price) || price <= 0) {
      setNotice("Giá phải là số nguyên lớn hơn 0.");
      return;
    }
    if (price < MIN_LISTING_PRICE && price !== Number(editingProduct.original_price)) {
      setNotice("Giá đăng bán mới tối thiểu là 50.000 VNĐ. Tin cũ dưới mức này chỉ được giữ nguyên giá hiện tại.");
      return;
    }
    setBusy(true);
    const { error } = await supabase.rpc("chogame_update_product", {
      p_product_id: editingProduct.id,
      p_game_name: editingProduct.game_name,
      p_description: editingProduct.description,
      p_price: price
    });
    setBusy(false);
    if (error) { setNotice("Không sửa được sản phẩm: " + error.message); setBusy(false); return; }
    const { error: credentialsError } = await supabase.rpc("chogame_set_product_credentials", {
      p_product_id: editingProduct.id,
      p_login_name: (editingProduct.login_name || "").trim(),
      p_login_password: editingProduct.login_password || "",
      p_delivery_note: (editingProduct.delivery_note || "").trim() || null
    });
    setBusy(false);
    if (credentialsError) { setNotice("Đã cập nhật mô tả nhưng chưa lưu được thông tin đăng nhập: " + credentialsError.message); return; }
    setEditingProduct(null);
    setNotice("Đã cập nhật. Sản phẩm chuyển về trạng thái chờ duyệt.");
    await Promise.all([loadMyProducts(), loadProducts()]);
  }

  async function loadNotifications(channel = (profile.role === "admin" ? "admin" : "user")) {
    if (!supabase || !user) return;
    if (channel === "admin") {
      const { data, error } = await supabase.rpc("chogame_admin_list_notification_history", {
        p_limit: 100,
        p_offset: 0
      });
      if (error) {
        setNotice("Không tải được lịch sử thông báo quản trị: " + error.message);
        return;
      }
      const rows = data || [];
      setNotifications(current => {
        const newestIds = new Set(rows.map(item => item.id));
        return [...rows, ...current.filter(item => !newestIds.has(item.id))];
      });
      setAdminNotificationHasMore(current => current || rows.length === 100);
      return;
    }
    const { data, error } = await supabase.rpc("chogame_list_notifications", {
      p_limit: 100,
      p_channel: channel
    });
    if (!error) setNotifications(data || []);
    else setNotice("Không tải được thông báo: " + error.message);
  }

  async function loadMoreAdminNotifications() {
    if (!supabase || !user || profile.role !== "admin" || adminNotificationLoadingMore || !adminNotificationHasMore) return;
    setAdminNotificationLoadingMore(true);
    const { data, error } = await supabase.rpc("chogame_admin_list_notification_history", {
      p_limit: 100,
      p_offset: notifications.length
    });
    setAdminNotificationLoadingMore(false);
    if (error) {
      setNotice("Không tải được thông báo cũ: " + error.message);
      return;
    }
    const rows = data || [];
    setNotifications(current => {
      const existing = new Set(current.map(item => item.id));
      return [...current, ...rows.filter(item => !existing.has(item.id))];
    });
    setAdminNotificationHasMore(rows.length === 100);
  }

  async function handleNotificationOpen(item) {
    if (!supabase || !item || notificationOpeningRef.current) return;
    notificationOpeningRef.current = true;
    try {
    const notificationChannel = item.recipient_role === "admin" ? "admin" : "user";
    const { error: readError } = await supabase.rpc("chogame_mark_notification_read", {
      p_notification_id: item.id,
      p_channel: notificationChannel
    });
    if (readError) setNotice("Không thể đánh dấu thông báo đã đọc: " + readError.message);
    setNotifications(rows => rows.map(row => row.id === item.id ? { ...row, read_at: row.read_at || new Date().toISOString() } : row));
    setNotificationsOpen(false);

    const type = item.notification_type || "";
    const isAdminNotification = item.recipient_role === "admin";
    const isMemberNotification = item.recipient_role === "user";
    const adminUser = profile.role === "admin";

    // The Admin inbox is isolated: never send an Admin notification to the member URL.
    if (isAdminRoute) {
      if (!adminUser) {
        setNotice("Tài khoản hiện tại không có quyền quản trị.");
        return;
      }
      if (!isAdminNotification) {
        setNotice("Đây là thông báo thành viên. Hãy mở trang CHỢGAME để xem.");
        return;
      }

      if (type.startsWith("support_") && item.reference_id) {
        const refreshed = await loadAdminData();
        const ticket = (refreshed?.support_tickets || []).find(row => row.id === item.reference_id);
        const archive = (refreshed?.support_archives || []).find(row => row.ticket_id === item.reference_id);
        const memberId = ticket?.user_id || archive?.user_id;
        const member = (refreshed?.profiles || []).find(row => row.user_id === memberId);
        if (member) {
          await openAdminMember(member, { tab: "support", ticketId: item.reference_id, focusId: item.reference_id });
        } else {
          setNotice("Không tìm thấy thành viên của cuộc trao đổi CSKH này.");
        }
        return;
      }

      if (type.startsWith("product_")) {
        setAdminSection("products");
        setAdminStatusFilter("pending");
        const refreshed = await loadAdminData();
        const product = (refreshed?.products || []).find(row => row.id === item.reference_id);
        if (product) await openAdminProduct(product);
        else setNotice("Không tìm thấy tin đăng trong dữ liệu mới tải. Hãy bấm Tải lại trong mục Sản phẩm.");
        return;
      }

      if (type.startsWith("deposit_")) {
        const refreshed = await loadAdminData();
        const row = (refreshed?.deposit_requests || []).find(value => value.id === item.reference_id);
        const member = row && (refreshed?.profiles || []).find(value => value.user_id === row.user_id);
        if (member) await openAdminMember(member, { tab: "finance", focusId: item.reference_id });
        else setNotice("Không tìm thấy phiếu nạp hoặc thành viên liên quan.");
        return;
      }

      if (type.startsWith("withdrawal_")) {
        const refreshed = await loadAdminData();
        const row = (refreshed?.withdrawal_requests || []).find(value => value.id === item.reference_id);
        const member = row && (refreshed?.profiles || []).find(value => value.user_id === row.user_id);
        if (member) await openAdminMember(member, { tab: "finance", focusId: item.reference_id });
        else setNotice("Không tìm thấy yêu cầu rút hoặc thành viên liên quan.");
        return;
      }

      if (type.startsWith("profile_")) {
        const refreshed = await loadAdminData();
        const member = (refreshed?.profiles || []).find(row => row.user_id === item.reference_id);
        if (member) await openAdminMember(member);
        else setNotice("Không tìm thấy hồ sơ thành viên được thông báo.");
        return;
      }

      if (type.startsWith("order_") || type.startsWith("escrow_")) {
        const isEscrowNotification = type.startsWith("escrow_");
        setAdminSection(isEscrowNotification ? "escrows" : "orders");
        const refreshed = await loadAdminData();
        const escrows = refreshed?.order_escrows || [];
        const orders = refreshed?.orders || [];
        const escrow = escrows.find(row => row.order_id === item.reference_id || row.id === item.reference_id);
        const order = orders.find(row => row.id === item.reference_id || row.id === escrow?.order_id);
        if (order) setSelectedAdminOrder({ ...order, escrow: escrow || escrows.find(row => row.order_id === order.id) || null });
        else if (escrow) setSelectedAdminOrder({ order_code: "Đơn hàng", id: escrow.order_id, escrow });
        else setNotice("Không tìm thấy đơn hàng được thông báo.");
        return;
      }

      if (type.startsWith("transaction_")) {
        setAdminSection("transactions");
        await loadAdminData();
      }
      return;
    }

    // If an Admin opens the storefront bell, preserve the selected notification
    // and open the matching record after the protected /admin route is ready.
    if (isAdminNotification) {
      if (adminUser) {
        const params = new URLSearchParams({
          openNotification: "1",
          notificationId: item.id || "",
          notificationType: type,
          referenceId: item.reference_id || ""
        });
        window.location.assign("/admin?" + params.toString());
      } else {
        setNotice("Đây là thông báo quản trị. Tài khoản hiện tại không có quyền xem.");
      }
      return;
    }
    if (!isMemberNotification) return;

    if (type.startsWith("support_") && item.reference_id) {
      setTab("account");
      setAccountSection("support");
      const { data } = await supabase.rpc("chogame_support_list_my_tickets");
      if (data) setSupportTickets(data);
      setSupportConversationOpen(true);
      await loadSupportMessages(item.reference_id);
      return;
    }
    if (type.startsWith("deposit_") || type.startsWith("withdrawal_")) {
      setTab("account");
      setAccountSection("wallet");
      await loadWallet(user);
      return;
    }
    if (type.startsWith("product_")) {
      setTab("account");
      setAccountSection("listings");
      await loadMyProducts();
      return;
    }
    if (type.startsWith("order_") || type.startsWith("escrow_") || type.startsWith("transaction_")) {
      setTab("orders");
      if (type.startsWith("order_") || type.startsWith("escrow_")) {
        const refreshedOrders = await loadOrders(user);
        const targetOrder = (refreshedOrders || []).find(order =>
          order.id === item.reference_id || order.escrow?.id === item.reference_id
        );
        if (targetOrder) {
          await loadOrderChat(targetOrder.id, false, targetOrder.moderation_warning || "");
          setNotice("Đã mở chi tiết đơn " + (targetOrder.order_code || targetOrder.code || "") + " và chat bàn giao.");
        } else {
          setNotice("Đã mở mục Đơn hàng nhưng không tìm thấy đơn tương ứng với thông báo. Hãy tải lại danh sách đơn.");
        }
      }
      return;
    }
    setNotice("Thông báo này chưa có trang chi tiết tương ứng.");
    } catch (error) {
      console.error("CHOGAME notification open error:", error);
      setNotificationsOpen(false);
      setNotice("Không mở được chi tiết thông báo: " + (error?.message || "Lỗi dữ liệu hoặc kết nối. Hãy thử tải lại."));
    } finally {
      notificationOpeningRef.current = false;
    }
  }

  async function markAllNotificationsRead() {
    if (!supabase || !user) return;
    const { error } = await supabase.rpc("chogame_mark_all_notifications_read", {
      p_channel: profile.role === "admin" ? "admin" : "user"
    });
    if (error) { setNotice("Không thể đánh dấu đã đọc: " + error.message); return; }
    setNotifications(rows => rows.map(row => ({ ...row, read_at: row.read_at || new Date().toISOString() })));
  }

  async function loadMySupportTickets() {
    if (!supabase || !user || profile.role === "admin") return;
    setSupportLoading(true);
    const { data, error } = await supabase.rpc("chogame_support_list_my_tickets");
    setSupportLoading(false);
    if (error) { setNotice("Không tải được hội thoại CSKH: " + error.message); return; }
    setSupportTickets(data || []);
  }

  async function supportMessagesWithUrls(messages) {
    return Promise.all((messages || []).map(async message => {
      if (!message.attachment_path) return message;
      const { data: signed } = await supabase.storage.from("chogame-support-files").createSignedUrl(message.attachment_path, 3600);
      return { ...message, attachment_url: signed?.signedUrl || null };
    }));
  }

  async function loadSupportMessages(ticketId, fallbackSnapshot = null) {
    if (!supabase || !user || !ticketId) return;
    setSupportLoading(true);
    const { data, error } = await supabase.rpc("chogame_support_get_messages", { p_ticket_id: ticketId });
    if (error) { setSupportLoading(false); setNotice("Không tải được tin nhắn CSKH: " + error.message); return; }
    const liveMessages = Array.isArray(data) ? data : [];
    const storedSnapshot = Array.isArray(fallbackSnapshot) ? fallbackSnapshot : [];
    const sourceMessages = liveMessages.length ? liveMessages : storedSnapshot.map((message,index)=>({
      ...message,
      id: message.id || ticketId + "-snapshot-" + index,
      sender_id: message.sender_id || null,
      read_at: message.read_at || null
    }));
    const messagesWithFiles = await supportMessagesWithUrls(sourceMessages);
    setSupportLoading(false);
    setSupportTicketId(ticketId);
    setSupportMessages(messagesWithFiles);
    setMemberActivity(current => current ? {
      ...current,
      support_tickets: (current.support_tickets || []).map(ticket =>
        ticket.id === ticketId ? { ...ticket, unread_count: 0 } : ticket
      )
    } : current);
    if (profile.role !== "admin") await loadNotifications("user");
    if (profile.role === "admin") {
      const [{ data: tickets }, { data: archives }] = await Promise.all([
        supabase.rpc("chogame_admin_list_support_tickets"),
        supabase.rpc("chogame_admin_list_support_archives")
      ]);
      setAdminData(current => ({ ...current, support_tickets: tickets || current.support_tickets, support_archives: archives || current.support_archives }));
    } else {
      await loadMySupportTickets();
    }
  }

  async function createSupportTicket(e) {
    e.preventDefault();
    if (!supabase || !user) { setNotice("Vui lòng đăng nhập để liên hệ CSKH."); return; }
    if (!supportSubject.trim() || !supportNewMessage.trim()) { setNotice("Vui lòng nhập tiêu đề và nội dung phản ánh."); return; }
    let attachmentPath = null;
    const file = supportAttachment;
    if (file) {
      const allowed = ["image/jpeg", "image/png", "image/webp"];
      if (!allowed.includes(file.type)) { setNotice("Chỉ nhận ảnh JPG, PNG hoặc WEBP."); return; }
      if (file.size > 5 * 1024 * 1024) { setNotice("Ảnh đính kèm tối đa 5 MB."); return; }
    }
    setSupportLoading(true);
    if (file) {
      const extension = (file.name.split(".").pop() || "jpg").toLowerCase().replace(/[^a-z0-9]/g, "");
      attachmentPath = user.id + "/" + Date.now() + "-" + Math.random().toString(36).slice(2, 9) + "." + extension;
      const { error: uploadError } = await supabase.storage.from("chogame-support-files").upload(attachmentPath, file, { contentType: file.type, upsert: false });
      if (uploadError) { setSupportLoading(false); setNotice("Không tải được ảnh đính kèm: " + uploadError.message); return; }
    }
    const { data, error } = await supabase.rpc("chogame_support_create_ticket", {
      p_subject: supportSubject.trim(),
      p_message: supportNewMessage.trim(),
      p_attachment_path: attachmentPath,
      p_attachment_name: file?.name || null
    });
    if (error) {
      if (attachmentPath) await supabase.storage.from("chogame-support-files").remove([attachmentPath]);
      setSupportLoading(false);
      setNotice("Không gửi được yêu cầu CSKH: " + error.message);
      return;
    }
    setSupportLoading(false);
    setSupportSubject("");
    setSupportNewMessage("");
    setSupportAttachment(null);
    setSupportConversationOpen(true);
    setNotice("Đã lưu phản ánh. Mã phiếu: " + data + ". Bạn có thể theo dõi phản hồi trong thông báo.");
    await loadMySupportTickets();
    await loadSupportMessages(data);
    await loadNotifications();
  }

  function chooseSupportReplyAttachment(file) {
    if (!file) { setSupportReplyAttachment(null); return; }
    if (!["image/jpeg", "image/png", "image/webp"].includes(file.type)) {
      setNotice("Ảnh tin nhắn chỉ nhận JPG, PNG hoặc WEBP.");
      return;
    }
    if (file.size > 5 * 1024 * 1024) {
      setNotice("Ảnh tin nhắn tối đa 5 MB.");
      return;
    }
    setSupportReplyAttachment(file);
  }

  async function sendSupportReply() {
    if (!supabase || !user || !supportTicketId) return;
    const file = supportReplyAttachment;
    const messageText = supportReply.trim() || (file ? "Đã gửi ảnh đính kèm." : "");
    if (!messageText) return;

    setSupportLoading(true);
    let attachmentPath = null;
    if (file) {
      const extension = (file.name.split(".").pop() || "jpg").toLowerCase().replace(/[^a-z0-9]/g, "");
      attachmentPath = user.id + "/" + Date.now() + "-" + Math.random().toString(36).slice(2, 9) + "." + extension;
      const { error: uploadError } = await supabase.storage.from("chogame-support-files").upload(
        attachmentPath, file, { contentType: file.type, upsert: false }
      );
      if (uploadError) {
        setSupportLoading(false);
        setNotice("Không tải được ảnh tin nhắn: " + uploadError.message);
        return;
      }
    }

    const { error } = await supabase.rpc("chogame_support_send_message", {
      p_ticket_id: supportTicketId,
      p_message: messageText,
      p_attachment_path: attachmentPath,
      p_attachment_name: file?.name || null
    });
    if (error) {
      if (attachmentPath) await supabase.storage.from("chogame-support-files").remove([attachmentPath]);
      setSupportLoading(false);
      setNotice("Không gửi được tin nhắn: " + error.message);
      return;
    }

    setSupportLoading(false);
    setSupportReply("");
    setSupportReplyAttachment(null);
    const repliedTicketId = supportTicketId;
    if (profile.role === "admin" && selectedMember?.user_id && adminSection === "profiles") {
      await openAdminMember(selectedMember, { tab: "support", ticketId: repliedTicketId, focusId: repliedTicketId });
    } else {
      await loadSupportMessages(repliedTicketId);
    }
    setNotice("Đã gửi tin nhắn chăm sóc khách hàng.");
  }

  function supportReplyComposer(placeholder, sendLabel = "Gửi tin nhắn") {
    return <div className="support-reply-box">
      <textarea rows="3" value={supportReply} onChange={e=>setSupportReply(e.target.value)} placeholder={placeholder}/>
      <div className="support-reply-tools">
        <label className="support-reply-attach">
          <span><Paperclip size={15}/> Đính kèm ảnh</span>
          <input type="file" accept="image/jpeg,image/png,image/webp" onChange={e=>{chooseSupportReplyAttachment(e.target.files?.[0] || null);e.target.value="";}}/>
        </label>
        <button type="button" className="primary" disabled={supportLoading||(!supportReply.trim()&&!supportReplyAttachment)} onClick={sendSupportReply}>
          <Send size={16}/> {supportLoading ? "Đang gửi..." : sendLabel}
        </button>
      </div>
      {supportReplyAttachment && <div className="support-file-selected">
        <ImageIcon size={16}/><span>{supportReplyAttachment.name}</span><small>{(supportReplyAttachment.size/1024/1024).toFixed(2)} MB</small>
        <button type="button" onClick={()=>setSupportReplyAttachment(null)}>Bỏ ảnh</button>
      </div>}
      <small className="muted">Tin nhắn có thể kèm ảnh JPG, PNG hoặc WEBP · tối đa 5 MB.</small>
    </div>;
  }

  async function adminResolveSupportTicket(ticket) {
    if (!ticket || !supportResolutionSummary.trim()) { setNotice("Nhập nội dung kết quả xử lý trước khi gửi cho thành viên."); return; }
    if (!window.confirm("Gửi kết quả xử lý cho thành viên của phiếu " + ticket.ticket_code + "? Hồ sơ chỉ được lưu mã CG-XULY khi thành viên xác nhận đã xử lý xong.")) return;
    setSupportLoading(true);
    const { error } = await supabase.rpc("chogame_support_resolve_ticket", {
      p_ticket_id: ticket.id,
      p_resolution_summary: supportResolutionSummary.trim()
    });
    setSupportLoading(false);
    if (error) { setNotice("Không gửi được kết quả xử lý: " + error.message); return; }
    setSupportResolutionSummary("");
    setSupportArchiveSelection(null);
    setNotice("Đã gửi kết quả xử lý. Thành viên có 24 giờ để xác nhận; nếu không phản hồi, hệ thống sẽ tự động xác nhận và lưu hồ sơ.");
    await loadSupportMessages(ticket.id);
    await loadNotifications();
  }

  async function adminRejectSupportTicket(ticket) {
    if (!ticket || !supabase) return;
    const reason = window.prompt("Nhập lý do từ chối phiếu CSKH (bắt buộc):");
    if (reason === null) return;
    if (reason.trim().length < 5) { setNotice("Lý do từ chối cần ít nhất 5 ký tự."); return; }
    setSupportLoading(true);
    const { data, error } = await supabase.rpc("chogame_admin_reject_support_ticket", {
      p_ticket_id: ticket.id,
      p_reason: reason.trim()
    });
    setSupportLoading(false);
    if (error) { setNotice("Không từ chối được phản ánh: " + error.message); return; }
    setNotice("Đã lưu lịch sử từ chối CSKH. Mã hồ sơ: " + data);
    setSupportArchiveSelection(null);
    await loadSupportMessages(ticket.id);
    await loadNotifications();
  }

  async function confirmSupportResolution(ticket) {
    if (!ticket || !ticket.id) return;
    if (!window.confirm("Bạn xác nhận vấn đề trong phiếu " + ticket.ticket_code + " đã được giải quyết xong? Sau khi xác nhận, CHỢGAME sẽ lưu hồ sơ và cấp mã tra cứu riêng.")) return;
    setSupportLoading(true);
    const { data, error } = await supabase.rpc("chogame_support_confirm_resolution", { p_ticket_id: ticket.id });
    setSupportLoading(false);
    if (error) { setNotice("Không xác nhận được kết quả: " + error.message); return; }
    setNotice("Đã xác nhận xử lý xong. Mã hồ sơ lưu trữ: " + data);
    await loadMySupportTickets();
    await loadSupportMessages(ticket.id);
    await loadNotifications();
  }

  async function loadAdminData() {
    if (!supabase || profile.role !== "admin") { setNotice("Tài khoản này không có quyền quản trị."); return; }
    setAdminLoading(true);
    const names = ["profiles","products","completed_products","orders","transactions","wallet_accounts","wallet_ledger","account_penalties","deposit_requests","withdrawal_requests","order_escrows","order_payouts","order_refunds","platform_fee_ledger","support_tickets","support_archives","revenue_summary","bank_transactions","platform_withdrawals","finance_overview"];
    const queries = [
      supabase.rpc("chogame_admin_list_members"),
      supabase.from("products").select("*").order("created_at",{ascending:false}).limit(500),
      supabase.rpc("chogame_admin_list_completed_products"),
      supabase.rpc("chogame_admin_list_orders"),
      supabase.from("transactions").select("*").order("created_at",{ascending:false}).limit(500),
      supabase.from("wallet_accounts").select("*").order("created_at",{ascending:false}).limit(500),
      supabase.from("wallet_ledger").select("*").order("created_at",{ascending:false}).limit(500),
      supabase.from("chogame_account_penalties").select("*").order("created_at",{ascending:false}).limit(500),
      supabase.rpc("chogame_admin_list_deposits_with_proof"),
      supabase.rpc("chogame_admin_list_withdrawals_with_proof"),
      supabase.from("order_escrows").select("*").order("created_at",{ascending:false}).limit(500),
      supabase.from("chogame_order_payouts").select("*").order("created_at",{ascending:false}).limit(500),
      supabase.from("chogame_order_refunds").select("*").order("created_at",{ascending:false}).limit(500),
      supabase.from("platform_fee_ledger").select("*").order("created_at",{ascending:false}).limit(500),
      supabase.rpc("chogame_admin_list_support_tickets"),
      supabase.rpc("chogame_admin_list_support_archives"),
      supabase.rpc("chogame_admin_get_revenue_summary"),
      supabase.from("chogame_bank_transactions").select("*").order("received_at",{ascending:false}).limit(300),
      supabase.from("chogame_platform_withdrawals").select("*").order("created_at",{ascending:false}).limit(200),
      supabase.rpc("chogame_admin_get_finance_overview")
    ];
    const [results, settingsResult] = await Promise.all([
      Promise.all(queries),
      supabase.from("chogame_platform_settings").select("*").eq("id",1).maybeSingle()
    ]);
    const updates = {};
    const errors = [];
    const errorMap = {};
    results.forEach((result,index) => {
      if (result.error) {
        errors.push(names[index] + ": " + result.error.message);
        errorMap[names[index]] = result.error.message;
      } else {
        updates[names[index]] = names[index] === "revenue_summary" ? (result.data || {}) : (result.data || []);
      }
    });
    if (!errorMap.order_payouts && Array.isArray(updates.order_payouts)) {
      updates.order_payouts = await Promise.all(updates.order_payouts.map(async payout => {
        if (!payout.proof_path) return payout;
        const { data, error } = await supabase.storage
          .from("chogame-payout-proofs")
          .createSignedUrl(payout.proof_path, 3600);
        return { ...payout, proof_url: error ? "" : (data?.signedUrl || "") };
      }));
    }
    const signedFiles = [
      ["deposit_requests","chogame-deposit-proofs"],
      ["withdrawal_requests","chogame-payout-proofs"],
      ["order_refunds","chogame-payout-proofs"],
      ["platform_withdrawals","chogame-payout-proofs"]
    ];
    for (const [key,bucket] of signedFiles) {
      if (errorMap[key] || !Array.isArray(updates[key])) continue;
      updates[key] = await Promise.all(updates[key].map(async row => {
        if (!row.proof_path) return row;
        const {data,error}=await supabase.storage.from(bucket).createSignedUrl(row.proof_path,3600);
        return {...row,proof_url:error?"":(data?.signedUrl||"")};
      }));
    }
    if (settingsResult.error) {
      errors.push("platform_settings: " + settingsResult.error.message);
      errorMap.platform_settings = settingsResult.error.message;
    } else {
      updates.platform_settings = settingsResult.data ? [settingsResult.data] : [];
      if (settingsResult.data) {
        setFeePercent(String(settingsResult.data.commission_percent ?? 5));
        setDepositBankCode(settingsResult.data.deposit_bank_code || "MBBank");
        setDepositBankAccount(settingsResult.data.deposit_bank_account || "");
        setDepositAccountName(settingsResult.data.deposit_account_name || "");
        setPayoutBankCode(settingsResult.data.payout_bank_code || "MBBank");
        setPayoutBankAccount(settingsResult.data.payout_bank_account || "");
        setPayoutAccountName(settingsResult.data.payout_account_name || "");
      }
    }
    setAdminErrors(errorMap);
    setAdminData(current => ({ ...current, ...updates }));
    if (errors.length) setNotice("Lỗi tải dữ liệu quản trị: " + errors.join(" | "));
    else setNotice("Đã tải dữ liệu quản trị.");
    setAdminLoading(false);
    return updates;
  }

  async function loadAdminAuctions() {
    if (!supabase || profile.role !== "admin") {
      setAdminAuctionsError("Tài khoản này không có quyền xem đấu giá.");
      return [];
    }
    setAdminAuctionsLoading(true);
    setAdminAuctionsError("");
    try {
      // Finalize sessions whose countdown has elapsed, then read the Admin-only auction ledger.
      await supabase.rpc("chogame_finalize_expired_auctions");
      const { data, error } = await supabase.rpc("chogame_admin_list_auctions");
      if (error) throw error;
      const rows = data || [];
      setAdminAuctions(rows);
      return rows;
    } catch (error) {
      setAdminAuctionsError(error?.message || "Không tải được dữ liệu đấu giá.");
      return [];
    } finally {
      setAdminAuctionsLoading(false);
    }
  }

  async function openAdminSection(section) {
    setAdminSearch("");
    setAdminStatusFilter(section === "products" ? "approved" : section === "deposits" ? "awaiting_review" : section === "orders" ? "handover" : "pending");
    if (section === "auctions") setAdminAuctionFilter("all");
    setAdminSection(section);
    if (section === "notifications") setNotificationFilter("all");
    setSelectedMember(null);
    await loadAdminData();
    if (section === "auctions") await loadAdminAuctions();
    if (section === "notifications") await loadNotifications("admin");
  }

  async function openAdminMember(member, options = {}) {
    if (!supabase || profile.role !== "admin" || !member?.user_id) {
      setNotice("Không thể mở hồ sơ thành viên này.");
      return;
    }
    setAdminSection("profiles");
    setSelectedMember(member);
    setMemberActivity(null);
    setMemberActivityTab(options.tab || "overview");
    setMemberActivityFocusId(options.focusId || null);
    setMemberActivitySelectedTicketId(options.ticketId || null);
    setMemberActivityLoading(true);
    const [
      { data, error },
      { data: supportHistory, error: supportHistoryError },
      { data: supportTimeline, error: supportTimelineError },
      { data: dossierExtra, error: dossierExtraError }
    ] = await Promise.all([
      supabase.rpc("chogame_admin_get_member_activity", { p_member_id: member.user_id }),
      supabase.rpc("chogame_admin_get_member_support_history", { p_member_id: member.user_id }),
      supabase.rpc("chogame_admin_get_member_support_timeline", { p_member_id: member.user_id }),
      supabase.rpc("chogame_admin_get_member_dossier_extra", { p_member_id: member.user_id })
    ]);
    setMemberActivityLoading(false);
    if (error) {
      setNotice("Không tải được toàn bộ lịch sử thành viên: " + error.message);
      return null;
    }
    if (supportHistoryError) {
      setNotice("Không tải được bản lưu hội thoại CSKH: " + supportHistoryError.message);
    }
    if (supportTimelineError) {
      setNotice("Không tải được dòng thời gian CSKH: " + supportTimelineError.message);
    }
    if (dossierExtraError) {
      setNotice("Không tải được tin đăng/đấu giá/chat của thành viên: " + dossierExtraError.message);
    }
    const supportById = new Map((supportHistory || []).map(ticket => [ticket.id,ticket]));
    const mergedTickets = (data?.support_tickets || []).map(ticket => {
      const archived = supportById.get(ticket.id);
      return archived ? {
        ...ticket,
        archive: {
          ...(ticket.archive || {}),
          ...archived,
          conversation_snapshot: archived.conversation_snapshot || []
        }
      } : ticket;
    });
    const timelineWithFiles = await supportMessagesWithUrls(supportTimeline || []);
    const dossier = {
      ...(data || {}),
      ...(dossierExtra || {}),
      support_tickets: mergedTickets,
      support_timeline: timelineWithFiles
    };
    setMemberActivity(dossier);
    const selectedTicketId = options.ticketId
      || (options.tab === "support" ? dossier?.support_tickets?.[0]?.id : null);
    if (selectedTicketId) {
      setMemberActivitySelectedTicketId(selectedTicketId);
      setSupportArchiveSelection(null);
      const ticket = mergedTickets.find(row=>row.id===selectedTicketId);
      await loadSupportMessages(selectedTicketId,ticket?.archive?.conversation_snapshot || []);
    }
    return dossier;
  }

  async function openMemberActivityNotification(item) {
    if (!item || !selectedMember || !supabase) return;
    // Admin can inspect a member's notification history, but must not mark a
    // member notification as read on that member's behalf.
    setMemberActivityFocusId(item.reference_id || item.id);
    const type = String(item.notification_type || "");
    if (type.startsWith("support_") && item.reference_id) {
      await openAdminMember(selectedMember, { tab: "support", ticketId: item.reference_id, focusId: item.reference_id });
      return;
    }
    if (type.startsWith("deposit_") || type.startsWith("withdrawal_")) {
      setMemberActivityTab("finance");
      return;
    }
    if (type.startsWith("order_") || type.startsWith("escrow_")) {
      const order = (memberActivity?.orders || []).find(row =>
        row.id === item.reference_id || row.escrow?.id === item.reference_id
      );
      if (order) {
        setAdminSection("orders");
        setSelectedAdminOrder(order);
      } else {
        setNotice("Không còn tìm thấy đơn tương ứng trong lịch sử thành viên.");
      }
      return;
    }
    if (type.startsWith("product_")) {
      const product = adminData.products.find(row => row.id === item.reference_id);
      if (product) {
        setAdminSection("products");
        await openAdminProduct(product);
      } else {
        setNotice("Sản phẩm liên quan không còn trong danh sách hiện tại.");
      }
    }
  }

  async function adminSaveDepositBank() {
    if (!supabase || profile.role !== "admin") return;
    const { error } = await supabase.rpc("chogame_admin_save_deposit_bank", {
      p_bank_code: depositBankCode.trim(),
      p_bank_account: depositBankAccount.trim(),
      p_account_name: depositAccountName.trim()
    });
    if (error) { setNotice("Không lưu được tài khoản nhận tiền: " + error.message); return; }
    setNotice("Đã lưu tài khoản nhận QR động. Nạp tự động vẫn khóa đến khi cấu hình và kiểm thử webhook SePay.");
    await loadAdminData();
  }

  async function adminSavePayoutBank() {
    if (!supabase || profile.role !== "admin") return;
    const { error } = await supabase.rpc("chogame_admin_save_payout_bank", {
      p_bank_code: payoutBankCode.trim(),
      p_bank_account: payoutBankAccount.trim(),
      p_account_name: payoutAccountName.trim()
    });
    if (error) { setNotice("Không lưu được tài khoản nhận doanh thu: " + error.message); return; }
    setNotice("Đã lưu tài khoản nhận doanh thu sàn.");
    await loadAdminData();
  }

  async function adminRequestPlatformWithdrawal() {
    if (!supabase || profile.role !== "admin") return;
    if (adminErrors.finance_overview || Number(adminData.finance_overview?.cash_shortfall || 0)>0) { setNotice("Không thể rút khi sổ đối soát đang lỗi hoặc thiếu bảo chứng tiền thành viên."); return; }
    const amount = Number(platformWithdrawAmount);
    if (!Number.isSafeInteger(amount) || amount <= 0) {
      setNotice("Nhập số tiền rút là số nguyên lớn hơn 0.");
      return;
    }
    const available = Number(adminData.finance_overview?.platform_available || 0);
    if (amount > available) {
      setNotice("Số tiền vượt doanh thu sàn có thể rút hiện tại.");
      return;
    }
    if (!window.confirm("Tạo yêu cầu rút " + money(amount) + " từ doanh thu thuộc sàn về tài khoản đã cấu hình? Tiền đang giữ cho thành viên và đơn hàng không bị đưa vào yêu cầu này.")) return;
    const { data, error } = await supabase.rpc("chogame_admin_request_platform_withdrawal", { p_amount: amount });
    if (error) { setNotice("Không tạo được yêu cầu rút doanh thu sàn: " + error.message); return; }
    setPlatformWithdrawAmount("");
    setNotice("Đã tạo lệnh " + (data?.request_code || "") + ". Hãy thực hiện một giao dịch chuyển khoản đến tài khoản nhận, sau đó lưu chứng từ tại lệnh này.");
    await loadAdminData();
  }

  async function adminCompletePlatformWithdrawal(row) {
    const file = platformWithdrawalProofFiles[row.id];
    if (!file) { setNotice("Tải ảnh chứng từ chuyển khoản doanh thu sàn trước khi xác nhận."); return; }
    if (!["image/jpeg","image/png","image/webp"].includes(file.type) || file.size > 5*1024*1024) {
      setNotice("Ảnh chứng từ phải là JPG, PNG hoặc WEBP và không quá 5 MB.");
      return;
    }
    const providerRef = window.prompt("Nhập mã tham chiếu giao dịch ngân hàng sau khi đã chuyển tiền thành công:");
    if (providerRef === null) return;
    if (!providerRef.trim()) { setNotice("Cần nhập mã tham chiếu giao dịch ngân hàng."); return; }
    setEscrowActionBusy(true);
    let proofPath = "";
    try {
      const extension = file.type === "image/png" ? "png" : file.type === "image/webp" ? "webp" : "jpg";
      const randomPart = window.crypto?.randomUUID?.() || (Date.now()+"-"+Math.random().toString(36).slice(2));
      proofPath = "platform-withdrawals/" + row.id + "/" + randomPart + "." + extension;
      const { error: uploadError } = await supabase.storage.from("chogame-payout-proofs").upload(proofPath,file,{
        cacheControl:"3600",contentType:file.type,upsert:false
      });
      if (uploadError) throw uploadError;
      const { error } = await supabase.rpc("chogame_admin_complete_platform_withdrawal", {
        p_withdrawal_id: row.id,
        p_provider_reference: providerRef.trim(),
        p_proof_path: proofPath
      });
      if (error) throw error;
      setPlatformWithdrawalProofFiles(current => { const next={...current}; delete next[row.id]; return next; });
      setNotice("Đã ghi nhận rút doanh thu sàn và lưu mã giao dịch cùng chứng từ.");
      await loadAdminData();
    } catch (error) {
      if (proofPath) { try { await supabase.storage.from("chogame-payout-proofs").remove([proofPath]); } catch {} }
      setNotice("Không hoàn tất được lệnh rút: " + (error?.message || "Lỗi không xác định."));
    } finally {
      setEscrowActionBusy(false);
    }
  }

  async function adminRejectPlatformWithdrawal(row) {
    const note = window.prompt("Nhập lý do hủy/từ chối lệnh rút doanh thu sàn:");
    if (note === null) return;
    if (!note.trim()) { setNotice("Cần nhập lý do từ chối."); return; }
    const { error } = await supabase.rpc("chogame_admin_reject_platform_withdrawal", {
      p_withdrawal_id: row.id,
      p_note: note.trim()
    });
    if (error) { setNotice(error.message); return; }
    setNotice("Đã từ chối lệnh rút. Số tiền được trả lại vào doanh thu sàn có thể rút.");
    await loadAdminData();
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

  async function adminConfirmDeposit(row) {
    if (!row?.proof_path || !row?.proof_url) { setNotice("Phiếu nạp chưa có ảnh biên lai để Admin đối soát. Không thể cộng tiền."); return; }
    if (!window.confirm("Bạn đã xem ảnh biên lai, kiểm tra sao kê ngân hàng, mã chuyển khoản và số tiền thực nhận khớp với phiếu này? Hệ thống sẽ cộng đúng " + money(row.amount) + " vào ví thành viên.")) return;
    const { error } = await supabase.rpc("chogame_admin_confirm_deposit", { p_deposit_id: row.id, p_provider_reference: null });
    if (error) { setNotice(error.message); return; }
    setNotice("Đã xác nhận khoản nạp và cộng đúng số tiền trên phiếu vào ví."); await loadAdminData();
  }

  async function adminRejectDeposit(row) {
    const note = window.prompt("Nhập lý do từ chối yêu cầu nạp:");
    if (note === null) return;
    if (!note.trim()) { setNotice("Cần nhập lý do từ chối."); return; }
    const { error } = await supabase.rpc("chogame_admin_reject_deposit", { p_deposit_id: row.id, p_note: note.trim() });
    if (error) { setNotice(error.message); return; }
    setNotice("Đã từ chối yêu cầu nạp và lưu lý do."); await loadAdminData();
  }

  async function adminApproveWithdrawal(row) {
    if (!window.confirm("Duyệt yêu cầu rút " + money(row.amount) + " của " + (row.full_name || "thành viên") + "? Số tiền vẫn được giữ trong ví chờ rút. Bạn cần chuyển khoản ngân hàng thực tế rồi mới xác nhận đã chuyển.")) return;
    const { error } = await supabase.rpc("chogame_admin_approve_withdrawal", { p_withdrawal_id: row.id });
    if (error) { setNotice(error.message); return; }
    setNotice("Đã duyệt yêu cầu rút. Hãy chuyển khoản thực tế rồi xác nhận đã chuyển tiền."); await loadAdminData();
  }

  async function adminCompleteWithdrawal(row) {
    const file = withdrawalProofFiles[row.id];
    if(!file){setNotice("Tải ảnh giao dịch chuyển tiền của CHỢGAME lên trước khi xác nhận rút tiền.");return;}
    if(!["image/jpeg","image/png","image/webp"].includes(file.type)||file.size>5*1024*1024){
      setNotice("Ảnh giao dịch phải là JPG, PNG hoặc WEBP và không quá 5 MB.");return;
    }
    const providerRef = window.prompt("Nhập mã tham chiếu giao dịch ngân hàng sau khi đã chuyển tiền thành công:");
    if (providerRef === null) return;
    if (!providerRef.trim()) { setNotice("Cần nhập mã tham chiếu giao dịch ngân hàng."); return; }
    setEscrowActionBusy(true);
    let proofPath="";
    try{
      const extension=file.type==="image/png"?"png":file.type==="image/webp"?"webp":"jpg";
      const randomPart=window.crypto?.randomUUID?.()||(Date.now()+"-"+Math.random().toString(36).slice(2));
      proofPath="withdrawals/"+row.id+"/"+randomPart+"."+extension;
      const {error:uploadError}=await supabase.storage.from("chogame-payout-proofs").upload(proofPath,file,{
        cacheControl:"3600",contentType:file.type,upsert:false
      });
      if(uploadError) throw uploadError;
      const {error}=await supabase.rpc("chogame_admin_complete_withdrawal",{
        p_withdrawal_id:row.id,p_provider_reference:providerRef.trim(),p_proof_path:proofPath
      });
      if(error) throw error;
      setWithdrawalProofFiles(current=>{const next={...current};delete next[row.id];return next;});
      setNotice("Đã lưu ảnh giao dịch của CHỢGAME, xác nhận chuyển tiền và hoàn tất yêu cầu rút.");
      await loadAdminData();
    }catch(error){
      if(proofPath){try{await supabase.storage.from("chogame-payout-proofs").remove([proofPath]);}catch{}}
      setNotice("Không xác nhận được khoản rút: "+(error?.message||"Lỗi không xác định."));
    }finally{setEscrowActionBusy(false);}
  }

  async function adminRejectWithdrawal(row) {
    const note = window.prompt("Lý do từ chối yêu cầu rút (bắt buộc):");
    if (note === null) return;
    if (!note.trim()) { setNotice("Cần nhập lý do từ chối."); return; }
    const { error } = await supabase.rpc("chogame_admin_reject_withdrawal", { p_withdrawal_id: row.id, p_note: note });
    if (error) { setNotice(error.message); return; }
    setNotice("Đã từ chối và hoàn lại số dư khả dụng."); await loadAdminData();
  }

  async function adminReleaseEscrow(row) {
    if (!supabase || profile.role !== "admin" || !row?.order_id) return false;
    if (row.status !== "awaiting_admin_release") {
      setNotice("Đơn chưa ở trạng thái chờ Admin quyết toán.");
      return false;
    }
    const payout = adminData.order_payouts.find(item => item.order_id === row.order_id);
    if (!payout) {
      setNotice("Chưa tải được hồ sơ quyết toán của đơn. Hãy làm mới dữ liệu quản trị.");
      return false;
    }

    const gross = Number(row.gross_amount || 0);
    const fee = Number(row.commission_amount || 0);
    const sellerNet = Number(row.seller_amount || 0);
    const confirmed = window.confirm(
      "XÁC NHẬN QUYẾT TOÁN NỘI BỘ BẰNG VÍ CHỢGAME.\\n\\n" +
      "Mã đơn: " + (row.order_code || row.order_id) + "\\n" +
      "Tiền đang giữ trong escrow: " + money(gross) + "\\n" +
      "Phí sàn ghi nhận: " + money(fee) + "\\n" +
      "CỘNG VÀO VÍ NGƯỜI ĐĂNG: " + money(sellerNet) + "\\n\\n" +
      "Khi xác nhận, hệ thống sẽ trừ " + money(gross) +
      " khỏi khoản đang giữ, cộng " + money(sellerNet) +
      " vào ví CHỢGAME của người đăng và ghi nhận " + money(fee) +
      " là doanh thu phí sàn. Không phát sinh chuyển khoản ngân hàng. Tiếp tục?"
    );
    if (!confirmed) return false;

    setEscrowActionBusy(true);
    try {
      const { error } = await supabase.rpc("chogame_admin_release_escrow", {
        p_order_id: row.order_id
      });
      if (error) throw error;

      setNotice("Đã quyết toán: cộng " + money(sellerNet) + " vào ví CHỢGAME người đăng và ghi nhận " + money(fee) + " phí sàn.");
      setAdminStatusFilter("all");
      await Promise.all([loadAdminData(), loadOrders(user), loadWallet(user), loadProducts()]);
      return true;
    } catch (error) {
      setNotice("Không thể quyết toán ví đơn hàng: " + (error?.message || "Lỗi không xác định."));
      return false;
    } finally {
      setEscrowActionBusy(false);
    }
  }

  const renderAdminPayoutPanel = row => {
    if (!row) return null;
    const payout = adminData.order_payouts.find(item => item.order_id === row.order_id);
    const sellerWallet = (adminData.wallet_accounts || []).find(item => item.user_id === row.seller_id);
    if (payout?.status === "paid" || payout?.status === "wallet_credited") {
      return <div className="admin-payout-paid">
        <div><b>ĐÃ QUYẾT TOÁN VÀO VÍ CHỢGAME NGƯỜI ĐĂNG</b><small>Đã cộng: {money(payout.seller_amount)} · Phí sàn: {money(payout.commission_amount)}</small></div>
        {payout.confirmed_at && <small>Admin xác nhận: {new Date(payout.confirmed_at).toLocaleString("vi-VN")}</small>}
        <small>Hình thức: Ghi có nội bộ vào ví CHỢGAME · Không qua ngân hàng.</small>
      </div>;
    }
    if (row.status !== "awaiting_admin_release") return null;
    return <div className="admin-payout-panel">
      <div className="admin-payout-panel-head">
        <b>QUYẾT TOÁN ĐƠN HÀNG · CỘNG TIỀN VÀO VÍ NGƯỜI ĐĂNG</b>
        <small>Tiền mua/đấu giá đang được CHỢGAME giữ trong escrow. Khi Admin xác nhận, hệ thống tự cộng tiền vào ví người đăng và ghi nhận phí sàn 5%; không cần thông tin ngân hàng hoặc ảnh chứng từ.</small>
      </div>
      <div className="admin-payout-breakdown">
        <span>Tổng tiền đơn đang giữ <b>{money(row.gross_amount)}</b></span>
        <span>Phí sàn ({row.commission_percent}%) <b>{money(row.commission_amount)}</b></span>
        <span>SỐ TIỀN CỘNG VÀO VÍ NGƯỜI ĐĂNG <b>{money(row.seller_amount)}</b></span>
      </div>
      <div className="admin-payout-bank">
        <span>Ví CHỢGAME của người đăng</span>
        <b>+{money(row.seller_amount)}</b>
        <strong>Số dư hiện tại: {money(sellerWallet?.available_balance || 0)}</strong>
      </div>
      <small className="admin-payout-confirm-note">Admin chỉ cần kiểm tra đúng đơn và bấm xác nhận. Hệ thống thực hiện bút toán ví nội bộ trong một giao dịch nguyên tử.</small>
      <button type="button" className="admin-payout-submit" disabled={!payout || escrowActionBusy}
        onClick={() => adminReleaseEscrow(row)}>
        <CheckCircle2 size={17}/>{escrowActionBusy ? "Đang quyết toán..." : "XÁC NHẬN CỘNG " + money(row.seller_amount) + " VÀO VÍ NGƯỜI ĐĂNG"}
      </button>
      {!payout && <small className="admin-payout-warning">Thiếu hồ sơ quyết toán. Hãy tải lại dữ liệu quản trị.</small>}
    </div>;
  };

  async function adminConfirmOrderRefund(row) {
    if(!supabase || profile.role!=="admin" || !row?.order_id) return false;
    const refund=(adminData.order_refunds||[]).find(item=>item.order_id===row.order_id);
    if(!refund || refund.status!=="pending"){
      setNotice("Không có khoản hoàn đơn đang chờ xác nhận hoặc khoản hoàn đã được xử lý.");
      return false;
    }
    const confirmed=window.confirm(
      "XÁC NHẬN HOÀN TIỀN NỘI BỘ BẰNG VÍ CHỢGAME.\\n\\n"+
      "Mã đơn: "+(row.order_code||row.order_id)+"\\n"+
      "HOÀN ĐỦ 100% VÀO VÍ NGƯỜI MUA/NGƯỜI THẮNG: "+money(refund.refund_amount)+"\\n"+
      "Phí sàn khấu trừ vào tiền hoàn: 0đ\\n\\n"+
      "Khi xác nhận, hệ thống sẽ trừ khoản tiền đang giữ và cộng lại đủ 100% vào ví CHỢGAME của người mua/người thắng. Khoản phạt người bán 5% (nếu có) được xử lý riêng, không trừ vào tiền hoàn. Không phát sinh chuyển khoản ngân hàng. Tiếp tục?"
    );
    if(!confirmed) return false;
    setEscrowActionBusy(true);
    try{
      const {error}=await supabase.rpc("chogame_admin_confirm_order_refund",{
        p_order_id:row.order_id
      });
      if(error) throw error;
      setNotice("Đã hoàn đủ 100% vào ví CHỢGAME của người mua/người thắng.");
      await Promise.all([loadAdminData(),loadOrders(user),loadWallet(user),loadProducts()]);
      return true;
    }catch(error){
      setNotice("Không thể hoàn tiền vào ví: "+(error?.message||"Lỗi không xác định."));
      return false;
    }finally{setEscrowActionBusy(false);}
  }

  const renderAdminRefundPanel = row => {
    if(!row) return null;
    const refund=(adminData.order_refunds||[]).find(item=>item.order_id===row.order_id);
    const sellerPenalty=(adminData.account_penalties||[]).find(item=>item.order_id===row.order_id&&item.user_id===row.seller_id)?.penalty_amount||0;
    if(!refund) return row.status==="awaiting_admin_refund"
      ? <div className="admin-payout-warning">Chưa tải được hồ sơ hoàn tiền. Hãy làm mới dữ liệu quản trị.</div>
      : null;
    if(refund.status==="paid") return <div className="admin-payout-paid">
      <div><b>ĐÃ HOÀN ĐỦ 100% VÀO VÍ CHỢGAME NGƯỜI MUA / NGƯỜI THẮNG</b><small>{money(refund.refund_amount)} · Không khấu trừ phí sàn vào khoản hoàn.</small></div>
      {refund.confirmed_at&&<small>Admin xác nhận: {new Date(refund.confirmed_at).toLocaleString("vi-VN")}</small>}
      <small>Hình thức: Ghi có nội bộ vào ví CHỢGAME · Không qua ngân hàng.</small>
    </div>;
    return <div className="admin-payout-panel admin-refund-payout-panel">
      <div className="admin-payout-panel-head">
        <b>QUYẾT TOÁN ĐƠN HÀNG · HOÀN 100% VÀO VÍ NGƯỜI MUA / NGƯỜI THẮNG</b>
        <small>Tiền đơn mua/đấu giá đang được CHỢGAME giữ trong escrow. Khi Admin xác nhận, hệ thống cộng lại đủ 100% vào ví CHỢGAME; không yêu cầu thông tin ngân hàng hoặc ảnh chứng từ.</small>
      </div>
      <div className="admin-payout-breakdown">
        <span>SỐ TIỀN HOÀN ĐỦ 100% <b>{money(refund.refund_amount)}</b></span>
        <span>Phí sàn khấu trừ vào tiền hoàn <b>0 đ</b></span>
        <span>Phạt người bán (khoản riêng) <b>{money(sellerPenalty)}</b></span>
      </div>
      <div className="admin-payout-bank">
        <span>Ví CHỢGAME của người mua / người thắng</span>
        <b>+{money(refund.refund_amount)}</b>
      </div>
      <small>Lý do xử lý: {refund.reason}</small>
      <small className="admin-payout-confirm-note">Admin xác nhận để hệ thống giải phóng toàn bộ tiền đang giữ và cộng lại vào ví người mua/người thắng.</small>
      <button type="button" className="admin-payout-submit" disabled={escrowActionBusy}
        onClick={()=>adminConfirmOrderRefund(row)}>
        <CheckCircle2 size={17}/>{escrowActionBusy?"Đang hoàn vào ví...":"XÁC NHẬN HOÀN "+money(refund.refund_amount)+" VÀO VÍ"}
      </button>
    </div>;
  };

  async function adminRefundEscrow(row) {
    if (!supabase || profile.role !== "admin" || !row?.order_id) return false;
    if (row.status !== "held") {
      setNotice("Đơn này không còn ở trạng thái có thể hoàn tiền sớm.");
      return false;
    }
    const note = window.prompt("Nhập lý do đưa khoản hoàn 100% vào hàng chờ cộng lại ví CHỢGAME (ít nhất 5 ký tự):");
    if (note === null) return false;
    if (note.trim().length < 5) {
      setNotice("Lý do hoàn tiền cần ít nhất 5 ký tự.");
      return false;
    }
    const confirmed = window.confirm("Tạo yêu cầu hoàn đủ "+money(row.gross_amount)+" về ví CHỢGAME của người mua. Tiền vẫn được giữ trong escrow cho đến khi Admin xác nhận cộng lại vào ví. Tiếp tục?");
    if (!confirmed) return false;
    const { error } = await supabase.rpc("chogame_admin_refund_escrow", { p_order_id: row.order_id, p_note: note.trim() });
    if (error) { setNotice(error.message); return false; }
    setNotice("Đã đưa khoản hoàn 100% vào hàng chờ cộng ví. Admin có thể xác nhận tại hồ sơ đơn hàng.");
    const refreshed=await loadAdminData();
    const updatedEscrow=refreshed?.order_escrows?.find(item=>item.order_id===row.order_id);
    if(updatedEscrow) setSelectedAdminOrder(current=>current?.id===row.order_id?{...current,escrow:updatedEscrow}:current);
    return true;
  }

  async function adminSaveCommission() {
    const value = Number(feePercent);
    if (!Number.isFinite(value) || value < 0 || value > 100) { setNotice("Phí nền tảng phải nằm trong khoảng 0–100%."); return; }
    const { error } = await supabase.rpc("chogame_admin_set_commission", { p_percent: value });
    if (error) { setNotice(error.message); return; }
    setNotice("Đã lưu tỷ lệ phí mới. Tỷ lệ chỉ áp dụng cho đơn tạo sau thời điểm này.");
    await loadAdminData();
  }

  // Direct /admin visits are redirected unless Supabase confirms the Admin role.
  useEffect(() => {
    if (!isAdminRoute || !authReady) return;
    if (!user) {
      window.location.replace("/");
      return;
    }
    if (!profileReady) return;
    if (profile.role !== "admin") {
      window.location.replace("/");
      return;
    }
    loadAdminData();
  }, [isAdminRoute, authReady, profileReady, user?.id, profile.role]);

  const canAccessAdmin = Boolean(user && profileReady && profile.role === "admin");

  // Complete an Admin notification opened from the storefront after /admin loads.
  useEffect(() => {
    if (!isAdminRoute || !canAccessAdmin || !supabase) return;
    const params = new URLSearchParams(window.location.search);
    if (params.get("showNotifications") === "1") {
      window.history.replaceState({}, document.title, "/admin");
      setAdminSection("notifications");
      loadNotifications("admin");
      return;
    }
    if (params.get("openNotification") !== "1") return;

    const notification = {
      id: params.get("notificationId"),
      notification_type: params.get("notificationType") || "",
      recipient_role: "admin",
      reference_id: params.get("referenceId") || null
    };
    window.history.replaceState({}, document.title, "/admin");
    handleNotificationOpen(notification);
  }, [isAdminRoute, canAccessAdmin, user?.id]);

  useEffect(() => {
    if (!supabase || !user || !depositTicket?.id || !["pending", "reported"].includes(depositTicket.status)) return;
    let active = true;
    const checkDeposit = async () => {
      const { data, error } = await supabase.from("deposit_requests")
        .select("*").eq("id", depositTicket.id).maybeSingle();
      if (!active || error || !data || data.status === depositTicket.status) return;
      await loadWallet(user);
      if (active) {
        setNotice(data.status === "confirmed"
          ? "Đã nhận tiền nạp " + money(data.amount) + " · " + (data.request_code || data.transfer_content) + " và cập nhật vào ví."
          : data.status === "rejected"
            ? "Phiếu nạp " + (data.request_code || data.transfer_content) + " bị từ chối: " + (data.admin_note || "Không có lý do.")
            : "Phiếu nạp " + (data.request_code || data.transfer_content) + " đã được báo chuyển khoản.");
      }
    };
    const timer = window.setInterval(checkDeposit, 5000);
    checkDeposit();
    return () => { active = false; window.clearInterval(timer); };
  }, [depositTicket?.id, depositTicket?.status, user?.id]);

  useEffect(() => {
    if (!notice) return undefined;
    const timer = window.setTimeout(() => setNotice(""), 8000);
    return () => window.clearTimeout(timer);
  }, [notice]);

  // Refresh an open support conversation so replies appear without a manual reload.
  useEffect(() => {
    if (!supabase || !user || !supportTicketId || !profileReady) return;
    let active = true;
    const refreshConversation = async () => {
      const { data, error } = await supabase.rpc("chogame_support_get_messages", { p_ticket_id: supportTicketId });
      if (active && !error) {
        const messagesWithFiles = await supportMessagesWithUrls(data || []);
        if (active) setSupportMessages(messagesWithFiles);
      }
      if (active && profile.role === "admin") {
        const { data: tickets } = await supabase.rpc("chogame_admin_list_support_tickets");
        if (tickets) setAdminData(current => ({ ...current, support_tickets: tickets }));
      } else if (active) {
        const { data: tickets } = await supabase.rpc("chogame_support_list_my_tickets");
        if (tickets) setSupportTickets(tickets);
      }
      if (active) await loadNotifications();
    };
    const timer = window.setInterval(refreshConversation, 5000);
    return () => { active = false; window.clearInterval(timer); };
  }, [supportTicketId, user?.id, profileReady, profile.role]);

  // Refresh the head of the inbox without discarding older pages already loaded by Admin.
  useEffect(() => {
    if (!supabase || !user || !profileReady) return;
    let active = true;
    const refresh = async () => {
      if (profile.role === "admin") {
        const { data, error } = await supabase.rpc("chogame_admin_list_notification_history", {
          p_limit: 100,
          p_offset: 0
        });
        if (active && !error) {
          const newest = data || [];
          setNotifications(current => {
            const newestIds = new Set(newest.map(item => item.id));
            return [...newest, ...current.filter(item => !newestIds.has(item.id))];
          });
          setAdminNotificationHasMore(current => current || newest.length === 100);
        }
      } else {
        const { data, error } = await supabase.rpc("chogame_list_notifications", {
          p_limit: 100,
          p_channel: "user"
        });
        if (active && !error) setNotifications(data || []);
      }
    };
    refresh();
    const timer = window.setInterval(refresh, 20000);
    return () => { active = false; window.clearInterval(timer); };
  }, [user?.id, profileReady, profile.role, isAdminRoute]);

  // Keep the Admin CSKH inbox fresh while the Admin page is open.
  useEffect(() => {
    if (!isAdminRoute || !canAccessAdmin || !supabase) return;
    let active = true;
    const refresh = async () => {
      const { data, error } = await supabase.rpc("chogame_admin_list_support_tickets");
      if (active && !error) setAdminData(current => ({ ...current, support_tickets: data || [] }));
    };
    refresh();
    const timer = window.setInterval(refresh, 20000);
    return () => { active = false; window.clearInterval(timer); };
  }, [isAdminRoute, canAccessAdmin, user?.id]);

  // Admin receives in-app notification and a refreshed list when a new withdrawal arrives.
  useEffect(() => {
    if (!isAdminRoute || !canAccessAdmin || !supabase) return;
    let active = true;
    const refreshWithdrawals = async () => {
      const { data, error } = await supabase.rpc("chogame_admin_list_withdrawals");
      if (!active || error) return;
      const rows = data || [];
      const pending = rows.filter(row => row.status === "pending");
      const known = knownWithdrawalIdsRef.current;
      const newRequests = known.initialized
        ? pending.filter(row => !known.ids.has(row.id))
        : [];
      known.ids = new Set(pending.map(row => row.id));
      known.initialized = true;
      setAdminData(current => ({ ...current, withdrawal_requests: rows }));
      if (newRequests.length) {
        const row = newRequests[0];
        setNotice("Yêu cầu rút mới: " + (row.request_code || row.id) + " · " + money(row.amount) + " · " + (row.full_name || "Thành viên"));
      }
    };
    refreshWithdrawals();
    const timer = window.setInterval(refreshWithdrawals, 15000);
    return () => { active = false; window.clearInterval(timer); };
  }, [isAdminRoute, canAccessAdmin, user?.id]);

  // Refresh deposit reports while Admin is on the dashboard so new "Đã chuyển khoản" clicks appear promptly.
  useEffect(() => {
    if (!isAdminRoute || !canAccessAdmin || !supabase) return;
    let active = true;
    const refreshDeposits = async () => {
      const { data, error } = await supabase.rpc("chogame_admin_list_deposits");
      if (!active || error) return;
      const rows = data || [];
      const reported = rows.filter(row => row.status === "reported");
      const known = knownDepositReportIdsRef.current;
      const newReports = known.initialized
        ? reported.filter(row => !known.ids.has(row.id))
        : [];
      known.ids = new Set(reported.map(row => row.id));
      known.initialized = true;
      setAdminData(current => ({ ...current, deposit_requests: rows }));
      if (newReports.length) {
        const row = newReports[0];
        setNotice("Thành viên vừa báo đã chuyển khoản: " + (row.request_code || row.id) + " · " + money(row.amount) + " · " + (row.full_name || "Thành viên"));
      }
    };
    refreshDeposits();
    const timer = window.setInterval(refreshDeposits, 10000);
    return () => { active = false; window.clearInterval(timer); };
  }, [isAdminRoute, canAccessAdmin, user?.id]);

  const nav = [
    ["home", "Trang chủ", Home],
    ["sell", "Đăng bán", PlusCircle],
    ["orders", "Đơn hàng", ClipboardList],
    ["account", "Tài khoản", UserRound]
  ];

  const adminSearchResults = useMemo(() => {
    const q = adminSearch.trim().toLocaleLowerCase("vi");
    if (!q) return [];
    const groups = [
      { section: "profiles", label: "Thành viên", rows: adminData.profiles, fields: ["member_code","full_name","email","phone","zalo_phone","user_id"] },
      { section: "products", label: "Sản phẩm", rows: adminData.products, fields: ["product_code","game_name","description","status","seller_id"] },
      { section: "orders", label: "Đơn hàng", rows: adminData.orders, fields: ["order_code","game_name","buyer_name","seller_name","status","transfer_content"] },
      { section: "deposits", label: "Phiếu nạp", rows: adminData.deposit_requests, fields: ["request_code","transfer_content","full_name","phone","status"] },
      { section: "withdrawals", label: "Phiếu rút", rows: adminData.withdrawal_requests, fields: ["request_code","full_name","phone","bank_name","bank_account","bank_holder","status"] },
      { section: "support", label: "CSKH", rows: [...adminData.support_tickets,...adminData.support_archives], fields: ["ticket_code","resolution_code","resolution_summary","subject","full_name","phone","last_message","status"] },
      { section: "transactions", label: "Giao dịch", rows: adminData.transactions, fields: ["payment_method","status","admin_note","order_id"] },
      { section: "wallet_ledger", label: "Sổ ví", rows: adminData.wallet_ledger, fields: ["entry_type","description","user_id","reference_id"] }
    ];
    return groups.flatMap(group => (group.rows || [])
      .filter(row => group.fields.some(key => String(row?.[key] ?? "").toLocaleLowerCase("vi").includes(q)))
      .map(row => ({
        section: group.section,
        label: group.label,
        id: row.ticket_id || row.id || row.user_id || row.order_id || row.reference_id,
        title: row.resolution_code || row.ticket_code || row.request_code || row.product_code || row.order_code || row.full_name || row.game_name || row.entry_type || row.payment_method || group.label,
        detail: [row.full_name,row.phone,row.game_name,row.subject,row.description,row.resolution_summary,row.status]
          .filter(Boolean).join(" · "),
        row
      }))
    ).slice(0,100);
  }, [adminSearch, adminData]);

  const filteredAdminMembers = useMemo(() => {
    const q = memberDirectorySearch.trim().toLocaleLowerCase("vi");
    const rows = (adminData.profiles || []).filter(row => row.role !== "admin");
    if (!q) return rows;
    return rows.filter(row => [
      row.member_code,row.full_name,row.email,row.phone,row.zalo_phone,
      row.bank_account,row.user_id
    ].some(value => String(value ?? "").toLocaleLowerCase("vi").includes(q)));
  }, [memberDirectorySearch, adminData.profiles]);

  const getAdminStatusBucket = (section, row) => {
    if (section === "orders") {
      const escrow = (adminData.order_escrows || []).find(item => item.order_id === row.id);
      if (escrow?.status === "held") return "handover";
      if (escrow?.status === "awaiting_admin_release") return "awaiting_admin_release";
      if (escrow?.status === "awaiting_admin_refund") return "awaiting_admin_refund";
      if (escrow?.status === "disputed") return "disputed";
      if (["released","completed","paid"].includes(escrow?.status)) return "confirmed";
      if (["refunded","rejected","cancelled","canceled"].includes(escrow?.status)) return "rejected";
      const orderStatus = String(row.status || "").toLowerCase();
      if (["completed","complete","confirmed","settled","released"].includes(orderStatus)) return "confirmed";
      if (["refunded","rejected","cancelled","canceled","failed","void"].includes(orderStatus)) return "rejected";
      return "pending";
    }
    if (section === "products") return row.archive_status === "completed" ? "completed" : (row.status === "hidden" ? "removed" : (row.status || "pending"));
    if (section === "deposits") {
      if (row.status === "confirmed") return "confirmed";
      if (row.status === "reported") return "awaiting_review";
      if (["rejected","expired"].includes(row.status)) return "rejected";
      return "pending";
    }
    if (section === "withdrawals") {
      if (row.status === "paid") return "confirmed";
      if (row.status === "approved") return "approved";
      if (row.status === "rejected") return "rejected";
      return "pending";
    }
    if (section === "support") {
      if (row.outcome === "rejected" || ["rejected","closed"].includes(row.status)) return "rejected";
      if (row.outcome === "confirmed" || row.status === "resolved") return "confirmed";
      return "pending";
    }
    if (section === "escrows") {
      if (["released","completed","paid"].includes(row.status)) return "confirmed";
      if (["refunded","rejected","cancelled","canceled"].includes(row.status)) return "rejected";
      return "pending";
    }
    const status = String(row.status || "").toLowerCase();
    if (["success","succeeded","paid","completed","complete","confirmed","settled","delivered","released"].includes(status)) return "confirmed";
    if (["failed","rejected","cancelled","canceled","refunded","error","void"].includes(status)) return "rejected";
    return "pending";
  };

  const adminStatusOptions = section => {
    if (section === "products") return [
      {value:"pending",label:"Chưa duyệt"},
      {value:"approved",label:"Đang bán"},
      {value:"rejected",label:"Đã từ chối"},
      {value:"sold",label:"Đang giao dịch"},
      {value:"completed",label:"Đã hoàn tất"},
      {value:"removed",label:"Đã gỡ"},
      {value:"all",label:"Tất cả"}
    ];
    if (section === "deposits") return [
      {value:"pending",label:"Chưa báo chuyển"},
      {value:"awaiting_review",label:"Chờ Admin xác nhận"},
      {value:"confirmed",label:"Đã cộng ví"},
      {value:"rejected",label:"Từ chối / hết hạn"},
      {value:"all",label:"Tất cả phiếu nạp"}
    ];
    if (section === "withdrawals") return [
      {value:"pending",label:"Chưa duyệt"},
      {value:"approved",label:"Đã duyệt · Chờ chuyển"},
      {value:"confirmed",label:"Đã chuyển tiền"},
      {value:"rejected",label:"Đã từ chối"},
      {value:"all",label:"Tất cả yêu cầu rút"}
    ];
    if (section === "orders") return [
      {value:"handover",label:"Đang chat · Chờ bàn giao"},
      {value:"awaiting_admin_release",label:"Chờ cộng ví người đăng"},
      {value:"awaiting_admin_refund",label:"Chờ hoàn vào ví người mua"},
      {value:"disputed",label:"Tranh chấp · Cần xử lý"},
      {value:"confirmed",label:"Đã hoàn tất"},
      {value:"rejected",label:"Đã hoàn tiền"},
      {value:"pending",label:"Chờ thanh toán / thiếu hồ sơ"},
      {value:"all",label:"Tất cả đơn hàng"}
    ];
    return [
      {value:"pending",label:"Chưa xử lý / đang chờ"},
      {value:"confirmed",label:"Đã xác nhận / hoàn tất"},
      {value:"rejected",label:"Đã từ chối / hoàn tiền"},
      {value:"all",label:"Tất cả"}
    ];
  };

  const adminProductRows = [
    ...(adminData.products || []).filter(row => row.status !== "completed"),
    ...(adminData.completed_products || []).map(row => ({ ...row, status: "completed", archive_status: "completed" }))
  ];

  const filterAdminRows = (section, rows) => (rows || []).filter(row => {
    if (adminStatusFilter === "all") return true;
    return getAdminStatusBucket(section,row) === adminStatusFilter;
  });

  const renderAdminStatusTabs = (section, rows) => (
    <div className="admin-status-tabs">
      {adminStatusOptions(section).map(option => {
        const count = option.value === "all"
          ? (rows || []).length
          : (rows || []).filter(row => getAdminStatusBucket(section,row) === option.value).length;
        return <button type="button" key={option.value}
          className={adminStatusFilter === option.value ? "active" : ""}
          onClick={() => setAdminStatusFilter(option.value)}>
          {option.label}<span>{count}</span>
        </button>;
      })}
    </div>
  );

  const renderNotificationBell = (placement) => user ? (
    <div className={"notification-area " + placement}>
      <button
        type="button"
        className="notification-bell"
        title="Thông báo"
        aria-label="Mở thông báo"
        aria-expanded={notificationsOpen}
        onClick={() => { setNotificationsOpen(open => !open); loadNotifications(profile.role === "admin" ? "admin" : "user"); }}
      >
        <Bell size={20}/>
        {notifications.some(item => !item.read_at) && (
          <span className="notification-count">
            {notifications.filter(item => !item.read_at).length > 99 ? "99+" : notifications.filter(item => !item.read_at).length}
          </span>
        )}
      </button>
      {notificationsOpen && (
        <div className="notification-popover">
          <div className="notification-head">
            <b>Thông báo</b>
            <button type="button" onClick={markAllNotificationsRead}>Đánh dấu đã đọc</button>
          </div>
          {notifications.length ? notifications.slice(0,20).map(item => (
            <button type="button" key={item.id} className={"notification-item " + (!item.read_at ? "unread" : "")} onClick={() => handleNotificationOpen(item)}>
              <span className="notification-dot">{!item.read_at ? "●" : "○"}</span>
              <span><b>{item.title}</b><small>{item.body}</small><time>{new Date(item.created_at).toLocaleString("vi-VN")}</time></span>
            </button>
          )) : <div className="empty notification-empty">Chưa có thông báo.</div>}
          <button type="button" className="notification-see-all" onClick={() => {
            setNotificationsOpen(false);
            if (profile.role === "admin") {
              if (isAdminRoute) { setAdminSection("notifications"); loadNotifications("admin"); }
              else window.location.assign("/admin?showNotifications=1");
            } else {
              setTab("account"); setAccountSection("notifications"); loadNotifications("user");
            }
          }}>Xem tất cả thông báo</button>
        </div>
      )}
    </div>
  ) : null;

  const currentTab = isAdminRoute ? "admin" : tab;

  const memberSideGroups = [
    { label: "BẮT ĐẦU", items: [
      { id: "home", label: "Chợ tài khoản", icon: Home },
      { id: "orders", label: "Đơn hàng của tôi", icon: ClipboardList }
    ]},
    { label: "KHU VỰC BÁN HÀNG", items: [
      { id: "sell", label: "Đăng bán tài khoản", icon: PlusCircle },
      { id: "listings", label: "Kho sản phẩm đã đăng", icon: Store }
    ]},
    { label: "TÀI CHÍNH", items: [
      { id: "wallet", label: "Ví · Nạp & rút tiền", icon: Wallet }
    ]},
    { label: "HỖ TRỢ", items: [
      { id: "notifications", label: "Trung tâm thông báo", icon: Bell },
      { id: "support", label: "Chăm sóc khách hàng", icon: Headphones },
      { id: "account", label: "Hồ sơ cá nhân", icon: UserRound }
    ]}
  ];
  const memberSideItems = memberSideGroups.flatMap(group => group.items);

  function openMemberSideItem(itemId) {
    if (itemId === "home" || itemId === "orders" || itemId === "sell") {
      setTab(itemId);
      return;
    }
    setTab("account");
    if (itemId === "listings") {
      setAccountSection("listings");
      loadMyProducts();
    } else if (itemId === "wallet") {
      setAccountSection("wallet");
      setWalletView("overview");
      loadWallet(user);
    } else if (itemId === "notifications") {
      setAccountSection("notifications");
      setNotificationFilter("all");
      loadNotifications("user");
    } else if (itemId === "support") {
      setAccountSection("support");
      loadMySupportTickets();
    } else {
      setAccountSection("profile");
    }
  }

  const memberAvatarText = (profile.full_name || user?.user_metadata?.full_name || "CH")
    .trim().charAt(0).toUpperCase();
  const unreadMemberNotifications = notifications.filter(item => !item.read_at).length;

  const notificationCategory = item => {
    const type = String(item?.notification_type || "").toLowerCase();
    if (type.startsWith("order_") || type.startsWith("escrow_")) return "orders";
    if (type.startsWith("deposit_") || type.startsWith("withdrawal_") || type.startsWith("transaction_")) return "finance";
    if (type.startsWith("product_")) return "listings";
    if (type.startsWith("support_")) return "support";
    return "system";
  };
  const notificationFilterOptions = [
    { value: "all", label: "Tất cả" },
    { value: "orders", label: "Đơn hàng" },
    { value: "finance", label: "Nạp / rút" },
    { value: "listings", label: "Sản phẩm" },
    { value: "support", label: "CSKH" },
    { value: "system", label: "Khác" }
  ];
  const visibleNotifications = notifications.filter(item =>
    notificationFilter === "all" || notificationCategory(item) === notificationFilter
  );

  const adminSidebarGroups = [
    { label: "ĐIỀU HÀNH", items: [
      ["overview", "Tổng quan", Home]
    ]},
    { label: "SÀN GIAO DỊCH", items: [
      ["products", "Quản lý sản phẩm", Store],
      ["orders", "Đơn hàng mua bán", ClipboardList],
      ["auctions", "Đơn hàng đấu giá", Gavel],
      ["escrows", "Tiền giữ & chi trả", Wallet]
    ]},
    { label: "THANH TOÁN & TÀI CHÍNH", items: [
      ["payments", "Thanh toán", Wallet],
      ["revenue", "Doanh thu sàn", Wallet],
      ["deposits", "Nạp tiền thành viên", PlusCircle],
      ["withdrawals", "Rút tiền thành viên", RefreshCw],
      ["wallets", "Số dư thành viên", Wallet],
      ["transactions", "Giao dịch thanh toán", ClipboardList],
      ["wallet_ledger", "Sổ biến động ví", Info]
    ]},
    { label: "THÀNH VIÊN & HỖ TRỢ", items: [
      ["profiles", "Thành viên", UserRound],
      ["support", "Khiếu nại / CSKH", Headphones],
      ["notifications", "Trung tâm thông báo", Bell],
      ["penalties", "Vi phạm & phí phạt", ShieldCheck]
    ]},
    { label: "CẤU HÌNH", items: [
      ["fees", "Cấu hình phí sàn", Filter],
      ["payment_settings", "Tài khoản nhận QR", Package]
    ]}
  ];
  const adminSidebarItems = adminSidebarGroups.flatMap(group => group.items);  const adminUnreadSupport = adminData.support_tickets.reduce((sum,ticket)=>sum+Number(ticket.unread_count||0),0);
  const adminUnreadNotifications = notifications.filter(item=>!item.read_at).length;
  const visibleOrders = orders.filter(order => {
    if (orderView === "buying") return order.buyer_id === user?.id;
    if (orderView === "selling") return order.seller_id === user?.id;
    if (orderView === "active") return ["held","awaiting_admin_release","disputed"].includes(order.escrow?.status);
    if (orderView === "history") return ["released","refunded"].includes(order.escrow?.status) || ["completed","cancelled"].includes(order.status);
    return true;
  });
  const orderViewOptions = [
    {value:"all",label:"Tất cả",count:orders.length},
    {value:"buying",label:"Đơn mua",count:orders.filter(x=>x.buyer_id===user?.id).length},
    {value:"selling",label:"Đơn bán",count:orders.filter(x=>x.seller_id===user?.id).length},
    {value:"active",label:"Đang xử lý",count:orders.filter(x=>["held","awaiting_admin_release","disputed"].includes(x.escrow?.status)).length},
    {value:"history",label:"Lịch sử",count:orders.filter(x=>["released","refunded"].includes(x.escrow?.status)||["completed","cancelled"].includes(x.status)).length}
  ];
  const adminPageTitle = adminSidebarItems.find(item=>item[0]===adminSection)?.[1] || "Tổng quan";

  return (
    <div className={"app " + (isAdminRoute ? "admin-app" : "member-app")}>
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
          {renderNotificationBell("notification-desktop")}
        </div>}
        {isAdminRoute && <button className="login" onClick={() => { window.location.href = "/"; }}>Về trang chủ</button>}

        {isAdminRoute && canAccessAdmin && <span className="admin-route-label"><ShieldCheck size={17}/> KHU VỰC ADMIN</span>}

        <div className="top-actions">
          {isAdminRoute && renderNotificationBell("notification-admin")}
          {!isAdminRoute && renderNotificationBell("notification-mobile")}
          {user ? (
            <>
              <button
                className="user-pill"
                title="Tài khoản của tôi"
                onClick={() => { if (!isAdminRoute) setTab("account"); }}
              >
                {user.user_metadata?.full_name || "Tài khoản của tôi"}
              </button>
              <button
                type="button"
                className="switch-google-account"
                title="Đổi tài khoản Google"
                aria-label="Đổi tài khoản Google đăng nhập"
                disabled={busy}
                onClick={signInWithGoogle}
              >
                <RefreshCw size={15}/><span>Đổi tài khoản Google</span>
              </button>
            </>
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

      {isAdminRoute && canAccessAdmin && (
        <aside className="admin-sidebar">
          <div className="admin-sidebar-profile">
            <div className="admin-sidebar-crown"><ShieldCheck size={27}/></div>
            <div><b>Admin CHỢGAME</b><span><i/> Trực tuyến</span></div>
          </div>
          <div className="admin-sidebar-caption">QUẢN TRỊ HỆ THỐNG</div>
          <nav className="admin-side-nav admin-side-nav-grouped">
            {adminSidebarGroups.map(group => (
              <div className="admin-nav-group" key={group.label}>
                <div className="admin-nav-group-label">{group.label}</div>
                {group.items.map(([key,label,Icon]) => (
                  <button type="button" key={key}
                    className={adminSection===key ? "active" : ""}
                    onClick={() => openAdminSection(key)}>
                    <Icon size={18}/><span>{label}</span>
                    {key==="support" && adminUnreadSupport>0 && <em>{adminUnreadSupport>99?"99+":adminUnreadSupport}</em>}
                    {key==="notifications" && adminUnreadNotifications>0 && <em>{adminUnreadNotifications>99?"99+":adminUnreadNotifications}</em>}
                    {key==="auctions" && adminAuctions.filter(row=>["waiting_first_bid","active"].includes(row.auction_status)).length>0 && <em>{adminAuctions.filter(row=>["waiting_first_bid","active"].includes(row.auction_status)).length}</em>}
                  </button>
                ))}
              </div>
            ))}
          </nav>
          <div className="admin-sidebar-summary">
            <b>THỐNG KÊ NHANH</b>
            <div><span><ClipboardList size={15}/> Đơn đang giữ</span><strong>{adminData.order_escrows.filter(x=>["held","awaiting_admin_release","disputed"].includes(x.status)).length}</strong></div>
            <div><span><UserRound size={15}/> Thành viên</span><strong>{adminData.profiles.filter(row=>row.role!=="admin").length}</strong></div>
            <div><span><Headphones size={15}/> Phiếu CSKH mở</span><strong>{adminData.support_tickets.filter(row=>row.status!=="closed").length}</strong></div>
            <button type="button" onClick={loadAdminData}><RefreshCw size={14}/> Làm mới dữ liệu</button>
          </div>
          <button type="button" className="admin-sidebar-home" onClick={()=>window.location.assign("/")}>
            <Home size={17}/> Về trang thành viên
          </button>
        </aside>
      )}

      {!isAdminRoute && (
        <aside className="member-sidebar">
          <div className="member-sidebar-profile">
            <div className="member-sidebar-avatar">{memberAvatarText || "C"}</div>
            <div className="member-sidebar-identity">
              <strong>{profile.full_name || user?.user_metadata?.full_name || "Thành viên CHỢGAME"}</strong>
              <span>{profile.role === "admin" ? "Quản trị viên" : user ? "Thành viên" : "Khách truy cập"}</span>
            </div>
          </div>

          <div className="member-sidebar-caption">KHÔNG GIAN GIAO DỊCH</div>
          <nav className="member-side-nav member-side-nav-grouped">
            {memberSideGroups.map(group => (
              <div className="member-nav-group" key={group.label}>
                <div className="member-nav-group-label">{group.label}</div>
                {group.items.map(item => {
                  const Icon = item.icon;
                  const isSectionActive = item.id === "listings"
                    ? tab === "account" && accountSection === "listings"
                    : item.id === "wallet"
                      ? tab === "account" && accountSection === "wallet"
                      : item.id === "notifications"
                        ? tab === "account" && accountSection === "notifications"
                        : item.id === "support"
                          ? tab === "account" && accountSection === "support"
                          : item.id === "account"
                            ? tab === "account" && accountSection === "profile"
                            : tab === item.id;
                  return <button type="button" key={item.id}
                    className={isSectionActive ? "active" : ""}
                    onClick={() => openMemberSideItem(item.id)}>
                    <Icon size={18}/><span>{item.label}</span>
                    {item.id === "notifications" && unreadMemberNotifications > 0 && (
                      <em>{unreadMemberNotifications > 99 ? "99+" : unreadMemberNotifications}</em>
                    )}
                  </button>;
                })}
              </div>
            ))}
          </nav>
          <div className="member-sidebar-wallet">
            <span>SỐ DƯ KHẢ DỤNG</span>
            <strong>{user ? money(wallet.available_balance) : "—"}</strong>
            <button type="button" onClick={() => openMemberSideItem("wallet")}>Quản lý ví <ChevronRight size={15}/></button>
          </div>
          <button className="member-sidebar-logout" type="button" onClick={signOut}>
            <LogOut size={17}/> Đăng xuất
          </button>
        </aside>
      )}

      {mobileMenu && (isAdminRoute ? canAccessAdmin : true) && (
        <div className={"mobile-menu " + (isAdminRoute ? "mobile-admin-menu" : "mobile-member-menu")}>
          {isAdminRoute
            ? adminSidebarGroups.map(group => (
              <div className="mobile-menu-group" key={group.label}>
                <small>{group.label}</small>
                {group.items.map(([id,label,Icon]) => <button type="button" key={id} onClick={() => {
                  openAdminSection(id);
                  setMobileMenu(false);
                }}><Icon size={17}/>{label}</button>)}
              </div>
            ))
            : memberSideGroups.map(group => (
              <div className="mobile-menu-group" key={group.label}>
                <small>{group.label}</small>
                {group.items.map(item => {
                  const Icon = item.icon;
                  return <button type="button" key={item.id} onClick={() => {
                    openMemberSideItem(item.id);
                    setMobileMenu(false);
                  }}><Icon size={17}/>{item.label}</button>;
                })}
              </div>
            ))}
        </div>
      )}

      {notice && (
        <div className="notice" role="alert" aria-live="assertive">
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

              <div className="market-type-tabs" role="tablist" aria-label="Loại tin đăng">
                <button type="button" className={marketFilter==="all"?"active":""} onClick={()=>setMarketFilter("all")}>Tất cả</button>
                <button type="button" className={marketFilter==="fixed"?"active":""} onClick={()=>setMarketFilter("fixed")}>Giá cố định</button>
                <button type="button" className={marketFilter==="auction"?"active":""} onClick={()=>setMarketFilter("auction")}>Đấu giá</button>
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
                    className="product product-clickable"
                    key={product.id}
                    role="button"
                    tabIndex={0}
                    aria-label={"Xem chi tiết " + (product.game_name || product.game || "sản phẩm")}
                    onClick={() => openPurchaseProduct(product)}
                    onKeyDown={event => {
                      if (event.key === "Enter" || event.key === " ") {
                        event.preventDefault();
                        openPurchaseProduct(product);
                      }
                    }}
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
                      {product.listing_type === "auction"
                        ? <span className="auction-card-badge">ĐANG ĐẤU GIÁ</span>
                        : <span className="verified"><ShieldCheck size={14}/> Đã duyệt</span>}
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

                      {product.listing_type === "auction" && <div className="auction-card-meta">
                        {product.auction ? <>
                          <small>{product.auction.bid_count ? "GIÁ CAO NHẤT" : "GIÁ KHỞI ĐIỂM"}</small>
                          <strong>{money(product.auction.current_price || product.auction.starting_price || product.price)}</strong>
                          <div><span>{product.auction.bid_count} lượt trả giá</span>
                            <b>{product.auction.auction_status==="waiting_first_bid"
                              ? "Chờ lượt đầu tiên"
                              : product.auction.auction_status==="active"
                                ? "Còn "+formatAuctionCountdown(new Date(product.auction.ends_at).getTime()-auctionClockNow)
                                : "Phiên chưa mở"}</b>
                          </div>
                        </> : <div className="auction-card-unavailable">Phiên đấu giá đang được kiểm tra. Chưa nhận lượt trả giá.</div>}
                      </div>}
                      <div className="product-foot">
                        <strong>{product.listing_type==="auction" ? "Đấu giá" : money(product.price)}</strong>
                        <button onClick={event=>{event.stopPropagation();openPurchaseProduct(product);}}>
                          {product.listing_type==="auction" ? "Tham gia đấu" : "Xem chi tiết"}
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

            {accountPenalties.some(item => Number(item.outstanding_amount || 0) > 0) && (
              <div className="order-chat-warning seller-debt-warning">
                <strong>⚠ TẠM KHÓA ĐĂNG BÁN</strong>
                <span>Tài khoản còn {money(accountPenalties.reduce((sum,item)=>sum+Number(item.outstanding_amount||0),0))} tiền phạt chưa thanh toán. Thanh toán hết khoản còn thiếu trong Ví để mở lại quyền đăng bán và giao dịch.</span>
              </div>
            )}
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

              <div className="listing-mode-picker">
                <div className="eyebrow">CHỌN HÌNH THỨC BÁN</div>
                <div className="listing-mode-tabs">
                  <button type="button" className={form.listingType==="fixed"?"active":""} onClick={()=>update("listingType","fixed")}>
                    <strong>BÁN GIÁ CỐ ĐỊNH</strong><small>Người mua thanh toán theo giá niêm yết.</small>
                  </button>
                  <button type="button" className={form.listingType==="auction"?"active":""} onClick={()=>update("listingType","auction")}>
                    <strong>ĐẤU GIÁ ĐẾM NGƯỢC</strong><small>Người trả giá cao nhất thắng khi hết giờ.</small>
                  </button>
                </div>
                <small className="muted">Tin đăng được Admin kiểm duyệt trước khi mở bán hoặc nhận lượt trả giá.</small>
              </div>
              <label>
                {form.listingType === "auction" ? "Giá khởi điểm (VNĐ) *" : "Giá bán (VNĐ) *"}
                <input required type="number" min={MIN_LISTING_PRICE} step="1" value={form.price}
                  onChange={e=>update("price",e.target.value)} placeholder="Tối thiểu 50.000"/>
                <small className="muted">{form.listingType==="auction" ? "Giá mở đầu; lượt đầu tiên phải từ mức này." : "Giá đăng bán tối thiểu: 50.000 VNĐ."}</small>
              </label>
              {form.listingType === "auction" && <div className="auction-listing-options">
                <div className="eyebrow">THIẾT LẬP PHIÊN ĐẤU GIÁ</div>
                <label>Bước giá tối thiểu (VNĐ) *<input type="number" min="1000" step="1000" required value={form.auctionMinIncrement} onChange={e=>update("auctionMinIncrement",e.target.value)}/><small>Mỗi lượt sau phải cao hơn giá hiện tại ít nhất mức này.</small></label>
                <label>Thời gian đếm ngược sau mỗi lượt trả giá *
                  <select required value={form.auctionCountdownMinutes} onChange={e=>update("auctionCountdownMinutes",e.target.value)}>
                    <option value="5">5 phút</option><option value="10">10 phút</option><option value="15">15 phút</option><option value="30">30 phút</option>
                  </select>
                  <small>Thời lượng cố định của phiên; mỗi lượt trả giá hợp lệ cao hơn sẽ đặt đồng hồ chạy lại đủ thời gian đã chọn.</small>
                </label>
                <div className="auction-rule-note">Admin duyệt xong thì đồng hồ chưa chạy. Đồng hồ chỉ bắt đầu từ lượt đấu giá đầu tiên; không có lượt cao hơn trước khi hết giờ thì người đang dẫn đầu thắng.</div>
              </div>}

              <div className="listing-credentials-box">
                <div className="eyebrow">THÔNG TIN ĐĂNG NHẬP GAME · BẢO MẬT</div>
                <label>
                  Tên đăng nhập game *
                  <input required maxLength="500" value={form.loginName} onChange={e=>update("loginName",e.target.value)} placeholder="Email / Số điện thoại / Tên tài khoản game"/>
                </label>
                <label>
                  Mật khẩu game *
                  <input required type="password" maxLength="1000" value={form.loginPassword} onChange={e=>update("loginPassword",e.target.value)} placeholder="Nhập mật khẩu đăng nhập game"/>
                </label>
                <label>
                  Ghi chú bàn giao (nếu có)
                  <textarea maxLength="2000" rows="2" value={form.deliveryNote} onChange={e=>update("deliveryNote",e.target.value)} placeholder="Ví dụ: server, máy chủ, lưu ý khi đăng nhập..."/>
                </label>
                <small>{form.listingType==="auction"
                  ? "Thông tin đăng nhập không hiển thị công khai. Khi phiên đấu giá kết thúc, thông tin được cung cấp riêng cho người thắng và Admin để kiểm tra, xử lý giao dịch."
                  : "Thông tin này được lưu riêng, không xuất hiện trên gian hàng công khai. Chỉ người bán, Admin và người mua sau khi thanh toán mới được xem."}</small>
              </div>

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
                  accept="image/jpeg,image/png,image/webp"
                  multiple
                  onChange={e => {
                    const files = Array.from(e.target.files || []);
                    if (files.length > 10) setNotice("Chỉ được chọn tối đa 10 ảnh.");
                    update("images", files.slice(0, 10));
                  }}
                />
                <small>{form.images.length} ảnh đã chọn</small>
              </label>

              <div className="callout">
                <ShieldCheck size={19} />
                Không ghi mật khẩu, OTP, mã khôi phục hoặc thông tin đăng nhập trong ảnh/mô tả công khai. Mật khẩu bàn giao phải nhập ở ô bảo mật phía trên.
              </div>

              <button className="primary full" type="submit">
                {form.listingType==="auction"?"Chốt đăng đấu giá":"Chốt đăng bán"}
                <ChevronRight size={18} />
              </button>
            </form>
          </section>
        )}
                {currentTab === "orders" && (
          <section className="form-wrap">
            <div className="eyebrow">TRUNG TÂM ĐƠN HÀNG</div><h2>Đơn hàng của tôi</h2>
            <p className="section-description">Xem đơn mua, đơn bán và trạng thái bàn giao. Bấm “Chi tiết đơn” để mở thông tin, hội thoại và chính sách của từng giao dịch.</p>
            <div className="workspace-filter-tabs order-filter-tabs">
              {orderViewOptions.map(option => <button type="button" key={option.value} className={orderView===option.value?"active":""} onClick={()=>setOrderView(option.value)}>{option.label}<b>{option.count}</b></button>)}
            </div>
            {visibleOrders.length ? visibleOrders.map(order => {
              const escrow = order.escrow;
              const isBuyer = order.buyer_id === user?.id;
              const isAuction = order.product?.listing_type === "auction";
              const alreadyConfirmed = isBuyer ? escrow?.buyer_confirmed : escrow?.seller_confirmed;
              const awaitingConfirm = escrow?.status === "held";
              const handoverCompleted = escrow?.status === "released" || order.status === "completed";
              const timeUntilDeadline = order.handover_deadline_at ? new Date(order.handover_deadline_at).getTime() - clockNow : 0;
              const showConfirmReminder = escrow?.status === "held" && !alreadyConfirmed && timeUntilDeadline > 0 && timeUntilDeadline <= 3 * 60 * 60 * 1000;
              const reminderMinutes = Math.max(1, Math.ceil(timeUntilDeadline / 60000));
              const orderRefunded = escrow?.status === "refunded" || order.status === "cancelled";
              const orderStatusLabel = handoverCompleted
                ? "ĐÃ BÀN GIAO THÀNH CÔNG"
                : orderRefunded
                  ? "ĐÃ TỪ CHỐI / HOÀN TIỀN"
                  : escrow?.status === "awaiting_admin_release"
                    ? "HAI BÊN ĐÃ XÁC NHẬN · CHỜ ADMIN QUYẾT TOÁN"
                    : escrow?.status === "held"
                      ? (isAuction ? "ĐÃ GIỮ TIỀN ĐẤU GIÁ · CHỜ KIỂM TRA" : "ĐÃ THANH TOÁN · ĐANG CHỜ BÀN GIAO")
                      : order.status === "paid_confirmed"
                        ? "ĐÃ THANH TOÁN"
                        : order.status || "ĐANG XỬ LÝ";
              const orderExpanded = expandedOrderId === order.id;
              return <article className={"order member-order-card "+(isAuction?"order-auction-card ":"order-fixed-card ")+(orderExpanded?"is-expanded":"")} key={order.id || order.code}>
                <div className="member-order-summary">
                  <div className="member-order-summary-main">
                    <div className="member-order-summary-topline">
                      <b>{order.order_code || order.code}</b>
                      <span className={"member-order-status "+(handoverCompleted?"success":orderRefunded?"refunded":"pending")}>{orderStatusLabel}</span>
                    </div>
                    <h3>{order.product?.game_name || "Đơn hàng"}</h3>
                    <div className="member-order-summary-meta">
                      <span>{isAuction ? (isBuyer?"NGƯỜI THẮNG ĐẤU GIÁ":"NGƯỜI BÁN ĐẤU GIÁ") : (isBuyer?"ĐƠN MUA":"ĐƠN BÁN")}</span>
                      {isAuction && <span className="order-auction-tag">{isBuyer?"ĐẤU GIÁ · NGƯỜI THẮNG":"ĐẤU GIÁ · NGƯỜI BÁN"}</span>}
                      <b>{money(order.amount)}</b>
                      <time>{order.created_at ? new Date(order.created_at).toLocaleDateString("vi-VN") : ""}</time>
                    </div>
                    {escrow?.status === "held" && alreadyConfirmed && <small className="member-order-waiting-note">Bạn đã xác nhận · đang chờ phía còn lại.</small>}
                    {escrow?.status === "awaiting_admin_release" && <small className="member-order-waiting-note">Hai bên đã xác nhận · chờ Admin xem xét và quyết toán.</small>}
                  </div>
                  <div className="member-order-summary-actions">
                    <button type="button" className="member-order-toggle" onClick={()=>{
                      const shouldExpand=!orderExpanded;
                      setExpandedOrderId(shouldExpand?order.id:null);
                      if(shouldExpand && escrow) loadOrderChat(order.id,false,order.moderation_warning);
                    }}>
                      {orderExpanded?"Thu gọn":"Chi tiết đơn & chat"}
                    </button>
                  </div>
                </div>
                {orderExpanded && <div className="member-order-expanded">
                <Package />
                <div className="member-order-details-main" style={{flex:1,minWidth:220}}>
                  <b>{order.order_code || order.code}</b>
                  <p>{order.product?.game_name || "Đơn hàng"} · {money(order.amount)}</p>
                  <small>Mã đơn: {order.order_code || order.code}</small>
                  {isAuction && <small className="order-auction-tag">{isBuyer?"ĐẤU GIÁ · NGƯỜI THẮNG":"ĐẤU GIÁ · NGƯỜI BÁN"}</small>}
                  {order.transfer_content && <small style={{display:"block"}}>Thông tin đơn: {order.transfer_content}</small>}
                  <small>Trạng thái: <strong className={handoverCompleted?"order-status-success":orderRefunded?"order-status-refunded":"order-status-pending"}>{orderStatusLabel}</strong></small>
                  {escrow && <small style={{display:"block"}}>{isAuction?"Người thắng":"Người mua"}: {escrow.buyer_confirmed?"Đã xác nhận":"Chưa xác nhận"} · Người bán: {escrow.seller_confirmed?"Đã xác nhận":"Chưa xác nhận"}</small>}
                  {handoverCompleted && <div className="order-final-success">
                    <b><CheckCircle2 size={16}/> ĐÃ BÀN GIAO THÀNH CÔNG</b>
                    <p>Hai bên đã xác nhận nhận và bàn giao tài khoản. Admin đã quyết toán; giao dịch được lưu trong lịch sử CHỢGAME.</p>
                  </div>}
                  {orderRefunded && <div className="order-final-refunded">
                    <b><AlertCircle size={16}/> ĐƠN ĐÃ TỪ CHỐI / HOÀN TIỀN</b>
                    <p>Giao dịch này không được tính là bàn giao thành công. Tiền đã được hoàn về số dư ví người mua theo kết quả xử lý.</p>
                  </div>}
                  {escrow?.status === "awaiting_admin_release" && <div className="order-waiting-admin">
                    <b>HAI BÊN ĐÃ XÁC NHẬN BÀN GIAO</b>
                    <p>Đơn đang chờ Admin kiểm tra và quyết toán. Hai bên không cần bấm xác nhận thêm.</p>
                  </div>}
                  {escrow?.status === "held" && alreadyConfirmed && <small className="order-confirmed-waiting">Bạn đã xác nhận. Đang chờ phía còn lại xác nhận bàn giao.</small>}
                  {escrow && <div className="order-chat-intro">
                    <div className="order-chat-intro-title"><MessageCircle size={17}/> CHAT RIÊNG CỦA ĐƠN HÀNG</div>
                    <p>{isAuction
                      ? (isBuyer
                        ? "Bạn là người thắng đấu giá. Dùng hội thoại này để trao đổi với người bán, kiểm tra quyền đăng nhập và ghi nhận mọi vấn đề trong thời hạn 24 giờ."
                        : "Phiên đấu giá đã kết thúc. Dùng hội thoại này để hướng dẫn người thắng kiểm soát tài khoản; mọi trao đổi được CHỢGAME lưu lại để Admin giám sát.")
                      : "Hai bên trao đổi việc thanh toán và bàn giao trực tiếp trên CHỢGAME. Số điện thoại, Zalo, Gmail và liên kết ngoài sàn không được phép chia sẻ."}</p>
                    {order.handover_deadline_at && <small>{isAuction?"Hạn kiểm tra tài khoản:":"Hạn xử lý đơn:"} {new Date(order.handover_deadline_at).toLocaleString("vi-VN")}</small>}
                  </div>}
                  {(activeOrderChatId===order.id ? orderChatWarning : order.moderation_warning) && <div className="order-chat-warning"><strong>⚠ CẢNH BÁO TỪ CHỢGAME</strong><span>{activeOrderChatId===order.id ? orderChatWarning : order.moderation_warning}</span></div>}
                  {escrow && <div className="order-chat-panel">
                    <div className="order-chat-panel-head">
                      <div><b>Hội thoại · {order.order_code || order.code}</b><small>Admin có quyền giám sát, lưu nội dung và rà soát khi có tranh chấp.</small></div>
                      <button type="button" className="secondary" onClick={()=>loadOrderChat(order.id,false,order.moderation_warning)}><RefreshCw size={14}/> Tải lại</button>
                    </div>
                    {activeOrderChatId===order.id ? <div className="order-chat-messages" ref={orderChatMessagesRef}>
                      {orderChatMessages.map(message=><div key={message.id} className={"order-chat-message "+(message.sender_id===user?.id?"mine":"theirs")}>
                        <small>{message.sender_id===user?.id?"Bạn":(order.buyer_id===user?.id?"Người bán":"Người mua")} · {new Date(message.created_at).toLocaleString("vi-VN")}</small>
                        <p>{message.body}</p>
                      </div>)}
                      {!orderChatMessages.length&&<div className="order-chat-empty">Chưa có tin nhắn. Hãy bắt đầu trao đổi về việc bàn giao tài khoản.</div>}
                    </div> : <div className="order-chat-empty">{orderChatLoading?"Đang tải hội thoại...":"Chưa tải hội thoại của đơn này."}<button type="button" className="secondary" onClick={()=>loadOrderChat(order.id,false,order.moderation_warning)}><MessageCircle size={14}/> Tải hội thoại</button></div>}
                    {activeOrderChatId===order.id && ["held","awaiting_admin_release","disputed"].includes(escrow?.status) ? <div className="order-chat-composer">
                      <textarea rows="3" maxLength="1000" value={orderChatDraft} onChange={e=>setOrderChatDraft(e.target.value)} placeholder="Nhập nội dung trao đổi trong sàn..."/>
                      <button type="button" className="primary" disabled={orderChatBusy||!orderChatDraft.trim()} onClick={()=>sendOrderChatMessage(order)}><Send size={15}/> Gửi</button>
                    </div> : activeOrderChatId===order.id ? <small className="muted">Đơn đã kết thúc. Hội thoại được lưu để tra cứu.</small> : null}
                  </div>}
                  {escrow?.status === "held" && !alreadyConfirmed && <div className="buyer-handover-alert">
                    <b>{isAuction
                      ? (isBuyer?"BẠN ĐÃ THẮNG · HÃY KIỂM TRA TÀI KHOẢN":"ĐÃ CÓ NGƯỜI THẮNG · VUI LÒNG BÀN GIAO")
                      : (isBuyer?"ĐANG CHỜ NHẬN TÀI KHOẢN":"ĐƠN ĐÃ THANH TOÁN · VUI LÒNG BÀN GIAO")}</b>
                    <p>{isAuction
                      ? (isBuyer
                        ? "Bạn có 24 giờ kể từ thời điểm bàn giao để đăng nhập, kiểm tra và xác nhận đã kiểm soát được tài khoản. Nếu có sự cố, hãy ghi rõ trong chat trước khi hết hạn."
                        : "Dùng chat để hướng dẫn người thắng kiểm tra tài khoản. Chỉ xác nhận bàn giao sau khi đã cung cấp đầy đủ thông tin và quyền truy cập.")
                      : (isBuyer
                        ? "Trao đổi với người bán trong chat. Chỉ xác nhận sau khi đã đăng nhập và kiểm tra đúng tài khoản."
                        : "Dùng chat riêng để gửi hướng dẫn và bàn giao đúng tài khoản game. Chỉ xác nhận sau khi đã bàn giao.")}</p>
                  </div>}

                  {escrow && <div className="order-handover-policy">
                    <b>{isAuction?"QUY ĐỊNH KIỂM TRA TÀI KHOẢN ĐẤU GIÁ":"CHÍNH SÁCH BÀN GIAO ĐƠN GIÁ CỐ ĐỊNH"}</b>
                    <p>{isAuction
                      ? (isBuyer
                        ? "NGƯỜI THẮNG: Có 24 giờ để đăng nhập, kiểm tra thông tin, quyền kiểm soát và tình trạng tài khoản. Nếu mật khẩu sai, tài khoản bị khóa hoặc nội dung khác tin đăng, không bấm xác nhận; hãy báo ngay trong chat và gửi bằng chứng trước khi hết hạn. CHỢGAME tiếp tục giữ tiền. Nếu Admin xác minh người bán cung cấp sai thông tin, người thắng được hoàn đủ 100% tiền trúng đấu giá; người bán bị phạt riêng 5% giá trị đơn nộp cho CHỢGAME. Khoản phạt này không bị trừ vào tiền hoàn."
                        : "NGƯỜI ĐĂNG ĐẤU GIÁ: Cam kết tên game, máy chủ, nhân vật, cấp độ, vật phẩm, tình trạng, ảnh, tên đăng nhập và mật khẩu đều chính xác. Người bán phải duy trì quyền truy cập, không thu hồi hoặc thay đổi thông tin trong thời gian kiểm tra. Nếu Admin xác minh tin đăng/bàn giao sai, người thắng được hoàn đủ 100%; người bán chịu phạt riêng 5% giá trị đơn nộp cho CHỢGAME. Khoản phạt được trừ từ số dư khả dụng, phần thiếu ghi nhận công nợ; không lấy từ tiền hoàn của người thắng.")
                      : (isBuyer
                        ? "NGƯỜI MUA: Chỉ xác nhận đã nhận sau khi đăng nhập và kiểm tra đúng tài khoản, đúng thông tin mô tả. Nếu có vấn đề, trao đổi trong chat và báo sàn trước khi xác nhận."
                        : "NGƯỜI BÁN: Chỉ xác nhận đã bàn giao sau khi đã cung cấp đầy đủ thông tin đăng nhập và hướng dẫn cho người mua. Mọi trao đổi cần thực hiện trong chat của đơn.")}</p>
                    {isAuction && <div className="order-auction-risk-note">
                      <b>⚠ CẢNH BÁO RỦI RO SAU KHI XÁC NHẬN</b>
                      <span>Tiền trúng đấu giá được CHỢGAME tạm giữ trong thời gian kiểm tra. Nếu Admin xác minh người bán đăng sai thông tin, người thắng được hoàn đủ 100% và người bán bị phạt riêng 5% giá trị đơn nộp cho sàn; khoản phạt không trừ vào tiền hoàn. Khi người thắng đã kiểm soát đúng tài khoản và bấm xác nhận, người thắng tự chịu rủi ro phát sinh sau đó do việc sử dụng, thay đổi hoặc để lộ thông tin từ phía mình; quy định này không miễn trách nhiệm cho gian lận có trước của người bán.</span>
                    </div>}
                    <small>Hội thoại được lưu trên CHỢGAME để đối chiếu khi phát sinh tranh chấp. Không chia sẻ thông tin liên hệ ngoài sàn.</small>
                  </div>}
                  {showConfirmReminder && <div className="order-confirm-reminder"><small>⏳ Còn {Math.floor(reminderMinutes/60)>0 ? Math.floor(reminderMinutes/60)+" giờ " : ""}{reminderMinutes%60>0 ? reminderMinutes%60+" phút" : ""} trước khi hết hạn 24 giờ. Vui lòng kiểm tra bàn giao và xác nhận đúng thực tế.</small></div>}
                  {awaitingConfirm && !alreadyConfirmed && <div className="order-confirm-bottom">
                    <div className="order-confirm-note">
                      <b>{isAuction ? (isBuyer?"Bạn xác nhận đã kiểm soát tài khoản":"Bạn xác nhận đã bàn giao tài khoản") : (isBuyer?"Bạn xác nhận đã nhận tài khoản":"Bạn xác nhận đã bàn giao tài khoản")}</b>
                      <p>{isAuction
                        ? (isBuyer?"Chỉ xác nhận khi bạn đã đăng nhập và kiểm soát được tài khoản.":"Chỉ xác nhận sau khi đã cung cấp đầy đủ thông tin để người thắng kiểm tra.")
                        : (isBuyer?"Chỉ xác nhận sau khi đã đăng nhập và kiểm tra đúng tài khoản.":"Chỉ xác nhận sau khi đã bàn giao đầy đủ thông tin cho người mua.")}</p>
                    </div>
                    <button className="primary order-confirm-action" disabled={walletBusy} onClick={()=>confirmOrderHandover(order)}>
                      <CheckCircle2 size={17}/>{walletBusy ? "Đang xác nhận..." : isAuction
                        ? (isBuyer?"Xác nhận đã kiểm soát tài khoản":"Xác nhận đã bàn giao thông tin")
                        : (isBuyer?"Xác nhận đã nhận tài khoản":"Xác nhận đã bàn giao tài khoản")}
                    </button>
                  </div>}
                  {awaitingConfirm && alreadyConfirmed && <div className="order-confirmed-panel">
                    <CheckCircle2 size={18}/>
                    <span>Bạn đã xác nhận. Đang chờ phía còn lại hoàn tất.</span>
                  </div>}
                </div>
                <aside className="order-action-panel">
                  <div className="order-progress-card">
                    <h4>Trạng thái đơn hàng</h4>
                    <div className="order-progress-step is-done"><i>✓</i><span>{isAuction?"Kết thúc phiên · giữ tiền":"Đã thanh toán"}</span></div>
                    <div className={"order-progress-step " + (escrow?.seller_confirmed ? "is-done" : "is-current")}><i>{escrow?.seller_confirmed ? "✓" : "2"}</i><span>{isAuction?"Người bán bàn giao thông tin":"Người bán bàn giao"}</span></div>
                    <div className={"order-progress-step " + (escrow?.buyer_confirmed ? "is-done" : (!escrow?.seller_confirmed ? "" : "is-current"))}><i>{escrow?.buyer_confirmed ? "✓" : "3"}</i><span>{isAuction?"Người thắng kiểm tra & xác nhận":"Người mua xác nhận"}</span></div>
                    <div className={"order-progress-step " + (handoverCompleted ? "is-done" : escrow?.status === "awaiting_admin_release" ? "is-current" : "")}><i>{handoverCompleted ? "✓" : "4"}</i><span>Admin quyết toán</span></div>
                  </div>
                  {isAuction && order.handover_deadline_at && escrow?.status === "held" && <div className="order-auction-review-timer">
                    <small>THỜI HẠN KIỂM TRA · 24 GIỜ</small>
                    <b>{timeUntilDeadline>0
                      ? Math.floor(timeUntilDeadline/3600000)+" giờ "+Math.floor((timeUntilDeadline%3600000)/60000)+" phút"
                      : "Đã hết thời hạn kiểm tra"}</b>
                    <span>{isBuyer?"Hãy kiểm tra tài khoản trước khi xác nhận.":"Đang chờ người thắng xác minh quyền kiểm soát tài khoản."}</span>
                  </div>}
                  {awaitingConfirm && alreadyConfirmed && <div className="order-confirmed-panel">
                    <CheckCircle2 size={18}/><span>Bạn đã xác nhận. Đang chờ phía còn lại hoàn tất.</span>
                  </div>}
                  {handoverCompleted && <span className="order-status-success">Đã bàn giao thành công</span>}
                  {orderRefunded && <span className="order-status-refunded">Đã từ chối / hoàn tiền</span>}
                  {escrow?.status === "awaiting_admin_release" && <span className="order-status-pending">Chờ Admin quyết toán</span>}
                </aside>
                </div>}
              </article>;
            }) : <div className="empty"><ClipboardList size={32}/><h3>Chưa có đơn hàng</h3><p>Các giao dịch mua bán của mày sẽ hiển thị tại đây.</p><button className="primary" onClick={()=>setTab("home")}>Xem tài khoản</button></div>}
          </section>
        )}

        {isAdminRoute && !canAccessAdmin && (
          <section className="form-wrap">
            <div className="empty">
              <ShieldCheck size={32}/>
              <h3>{!authReady || (user && !profileReady) ? "Đang xác minh quyền Admin..." : "Không có quyền truy cập"}</h3>
              <p>{!authReady || (user && !profileReady) ? "Hệ thống đang kiểm tra tài khoản." : "Tài khoản thành viên không được truy cập khu vực Admin."}</p>
              <button className="primary" onClick={()=>window.location.replace("/")}>Về trang thành viên</button>
            </div>
          </section>
        )}

        {isAdminRoute && canAccessAdmin && (
          <section className="form-wrap admin-workspace">
            <div className="admin-page-head">
              <div>
                <div className="eyebrow">TRUNG TÂM ĐIỀU HÀNH · CHỢGAME</div>
                <h2>{adminPageTitle}</h2>
                <small data-build={CHOGAME_BUILD_ID}>Hệ thống quản trị · {CHOGAME_BUILD_ID}</small>
              </div>
              <div className="admin-page-actions">
                <button type="button" onClick={()=>{loadAdminData();if(adminSection==="auctions")loadAdminAuctions();}} disabled={adminLoading||adminAuctionsLoading}>
                  <RefreshCw size={15}/> {adminLoading||adminAuctionsLoading?"Đang tải...":"Làm mới"}
                </button>
                <button type="button" className="admin-home-action" onClick={()=>window.location.assign("/")}>
                  <Home size={15}/> Trang thành viên
                </button>
              </div>
            </div>
            {!user ? (
              <div className="empty"><ShieldCheck size={32}/><h3>Đăng nhập tài khoản quản trị</h3><p>Đăng nhập bằng Gmail đã được cấp role admin trong Supabase.</p><button className="primary" onClick={signIn}>Đăng nhập</button></div>
            ) : profile.role !== "admin" ? <div className="empty">Tài khoản này không có quyền quản trị.</div> : <>
              <div className="admin-search-wrap">
                <Search size={19}/>
                <input value={adminSearch} onChange={e=>setAdminSearch(e.target.value)} placeholder="Tìm tên thành viên, SĐT, mã sản phẩm, mã đơn, phiếu nạp/rút hoặc CSKH..."/>
                {adminSearch && <button type="button" onClick={()=>setAdminSearch("")}>Xóa</button>}
              </div>
              <div className="admin-quick-actions">
                <button type="button" className="admin-support-shortcut" onClick={()=>openAdminSection("support")}>
                  <Headphones size={19}/>
                  <span><b>Chăm sóc khách hàng</b><small>Hộp thư và hồ sơ xử lý</small></span>
                  {adminData.support_tickets.reduce((sum,ticket)=>sum+Number(ticket.unread_count||0),0)>0 && <em>{adminData.support_tickets.reduce((sum,ticket)=>sum+Number(ticket.unread_count||0),0)}</em>}
                  <ChevronRight size={18}/>
                </button>
                <button type="button" className="admin-notifications-shortcut" onClick={()=>{setAdminSection("notifications");loadNotifications();}}>
                  <Bell size={19}/><span><b>Thông báo</b><small>Đơn hàng · nạp/rút · phản ánh</small></span>
                  {notifications.filter(item=>!item.read_at).length>0 && <em>{notifications.filter(item=>!item.read_at).length}</em>}
                  <ChevronRight size={18}/>
                </button>
              </div>
              {adminSearch.trim() ? (
                <div className="admin-search-results">
                  <div className="row-between"><h3>Kết quả tìm kiếm</h3><small>{adminSearchResults.length} kết quả · tìm trên toàn bộ dữ liệu Admin</small></div>
                  {adminSearchResults.length ? adminSearchResults.map((result,index)=><button type="button" className="admin-search-result" key={result.section+"-"+result.id+"-"+index} onClick={()=>{
                    setAdminSection(result.section);
                    setAdminSearch("");
                    if(result.section==="profiles") openAdminMember(result.row);
                    if(result.section==="support"){
                      setSupportTicketId(result.row.ticket_id || result.row.id);
                      if(result.row.ticket_id) setSupportArchiveSelection(result.row);
                      else setSupportArchiveSelection(null);
                      loadSupportMessages(result.row.ticket_id || result.row.id);
                    }
                  }}>
                    <span className="search-result-type">{result.label}</span>
                    <span className="search-result-main"><b>{result.title}</b><small>{result.detail || result.section}</small></span>
                    <ChevronRight size={17}/>
                  </button>) : <div className="empty">Không tìm thấy dữ liệu phù hợp. Thử mã phiếu, mã đơn, tên, Gmail hoặc số điện thoại khác.</div>}
                </div>
              ) : adminLoading ? <div className="empty">Đang tải dữ liệu...</div> : adminSection==="overview" ? (
                <>
                <button type="button" className="admin-revenue-overview" onClick={()=>openAdminSection("revenue")}>
                  <div><span className="eyebrow">TỔNG DOANH THU PHÍ SÀN</span><strong>{money(adminData.revenue_summary?.total_platform_revenue || 0)}</strong><small>Nhấn để xem tổng doanh thu và phí phạt</small></div>
                  <div className="admin-revenue-overview-side"><span>Tổng phí phạt: <b>{money(adminData.revenue_summary?.total_penalties || 0)}</b></span><ChevronRight size={21}/></div>
                </button>
                <div className="product-grid">
                  {[
                    ["profiles","Thành viên",adminData.profiles.filter(row=>row.role!=="admin").length],
                    ["products","Sản phẩm",adminData.products.length],
                    ["orders","Đơn hàng",adminData.orders.length],
                    ["deposits","Yêu cầu nạp",adminData.deposit_requests.length],
                    ["withdrawals","Yêu cầu rút",adminData.withdrawal_requests.length],
                    ["support","Phiếu CSKH đang mở",adminData.support_tickets.filter(row=>row.status!=="closed").length],
                    ["escrows","Đơn đang giữ tiền",adminData.order_escrows.filter(x=>["held","awaiting_admin_release","disputed"].includes(x.status)).length]
                  ].map(([section,label,value])=>(
                    <button type="button" className="product admin-stat" key={label} onClick={()=>openAdminSection(section)}>
                      <span className="product-body"><span className="eyebrow">{label}</span><strong>{value}</strong><small>Xem chi tiết →</small></span>
                    </button>
                  ))}
                </div>
                </>
              ) : adminSection==="payments" ? (
                <div className="admin-payments-hub">
                  <div className="admin-payments-intro">
                    <div>
                      <div className="eyebrow">TRUNG TÂM DÒNG TIỀN CHỢGAME</div>
                      <h3>Thanh toán & giao dịch</h3>
                      <p>Tiền người mua nạp được ghi nhận tự động qua SePay. Tiền người bán giữ trong ví nội bộ; doanh thu phí sàn được theo dõi riêng để rút về tài khoản của chủ sàn.</p>
                    </div>
                    <button type="button" onClick={loadAdminData}><RefreshCw size={15}/> Làm mới</button>
                  </div>

                  <div className="admin-payments-kpis">
                    <article className="admin-payments-kpi primary">
                      <span>DOANH THU SÀN CÓ THỂ RÚT</span>
                      <strong>{money(adminData.finance_overview?.platform_available || 0)}</strong>
                      <small>Bị giới hạn bởi doanh thu đã ghi sổ và tiền nạp đã xác nhận sau khi bảo đảm toàn bộ số dư thành viên.</small>
                    </article>
                    <article className="admin-payments-kpi">
                      <span>TỔNG DOANH THU ĐÃ GHI NHẬN</span>
                      <strong>{money(adminData.finance_overview?.platform_earned || 0)}</strong>
                      <small>Hoa hồng giao dịch: {money(adminData.finance_overview?.commission_revenue || 0)} · Phí phạt đã thu: {money(adminData.finance_overview?.collected_penalties || 0)}</small>
                    </article>
                    <article className="admin-payments-kpi">
                      <span>SỐ DƯ THUỘC THÀNH VIÊN</span>
                      <strong>{money(adminData.finance_overview?.member_wallet_liability || 0)}</strong>
                      <small>Gồm số dư khả dụng, số dư đang giữ và khoản chờ rút của thành viên.</small>
                    </article>
                    <article className="admin-payments-kpi">
                      <span>TIỀN ĐANG GIỮ THEO ĐƠN</span>
                      <strong>{money(adminData.finance_overview?.active_escrow_gross || 0)}</strong>
                      <small>Đang chờ bàn giao, xác nhận hoặc xử lý khiếu nại. Đã nằm trong sổ ví thành viên.</small>
                    </article>
                  </div>

                  {adminErrors.finance_overview ? (
                    <div className="callout"><Info size={16}/> Không đọc được sổ đối soát an toàn: {adminErrors.finance_overview}. Tạm khóa thao tác rút doanh thu cho đến khi tải lại thành công.</div>
                  ) : Number(adminData.finance_overview?.cash_shortfall || 0) > 0 ? (
                    <div className="callout admin-payments-danger"><ShieldCheck size={17}/> Sổ tiền đang thiếu bảo chứng {money(adminData.finance_overview.cash_shortfall)} so với nghĩa vụ ví thành viên. Chức năng rút doanh thu sẽ bị giới hạn về 0 cho đến khi đối soát xong.</div>
                  ) : (
                    <div className="admin-payments-backing-note"><ShieldCheck size={16}/> Đã đối chiếu sổ: doanh thu có thể rút bị giới hạn đồng thời bởi doanh thu đã ghi nhận và tiền còn dư sau khi trừ nghĩa vụ ví thành viên. Đây là số ước tính theo sổ CHỢGAME, không phải số dư ngân hàng realtime.</div>
                  )}

                  <div className="admin-payments-shortcuts">
                    <button type="button" onClick={()=>openAdminSection("deposits")}><PlusCircle size={17}/> Nạp tiền thành viên <small>{adminData.deposit_requests.length} phiếu</small></button>
                    <button type="button" onClick={()=>openAdminSection("withdrawals")}><RefreshCw size={17}/> Rút tiền thành viên <small>{adminData.withdrawal_requests.filter(row=>["pending","approved"].includes(row.status)).length} đang xử lý</small></button>
                    <button type="button" onClick={()=>openAdminSection("escrows")}><Wallet size={17}/> Tiền giữ đơn hàng <small>{adminData.order_escrows.filter(row=>["held","awaiting_admin_release","disputed"].includes(row.status)).length} đơn</small></button>
                    <button type="button" onClick={()=>openAdminSection("wallet_ledger")}><ClipboardList size={17}/> Sổ giao dịch ví</button>
                  </div>

                  <div className="admin-payments-columns">
                    <section className="wallet-panel admin-platform-cashout">
                      <div className="eyebrow">RÚT DOANH THU CỦA SÀN</div>
                      <h3>Rút về tài khoản chủ sàn</h3>
                      <p className="muted">Chỉ rút phần doanh thu CHỢGAME đã ghi nhận. Không lấy tiền nạp còn nằm trong ví thành viên, tiền đơn hàng đang giữ hoặc khoản cần hoàn.</p>
                      <div className="admin-platform-bank-card">
                        <div><small>TÀI KHOẢN NHẬN DOANH THU</small><b>{payoutBankCode || "Chưa cấu hình"}</b></div>
                        <div><small>SỐ TÀI KHOẢN</small><b>{payoutBankAccount ? "•••• " + payoutBankAccount.slice(-4) : "Chưa cấu hình"}</b></div>
                        <div><small>CHỦ TÀI KHOẢN</small><b>{payoutAccountName || "Chưa cấu hình"}</b></div>
                        <button type="button" onClick={()=>openAdminSection("payment_settings")}>Cấu hình tài khoản</button>
                      </div>
                      <form className="admin-platform-cashout-form" onSubmit={event=>{event.preventDefault();adminRequestPlatformWithdrawal();}}>
                        <label>Số tiền muốn rút (VNĐ)
                          <input type="number" min="1" step="1" required value={platformWithdrawAmount} onChange={event=>setPlatformWithdrawAmount(event.target.value)} placeholder="Nhập số tiền muốn rút"/>
                        </label>
                        <button type="submit" className="primary" disabled={!Number(adminData.finance_overview?.platform_available || 0) || !!adminErrors.finance_overview || Number(adminData.finance_overview?.cash_shortfall || 0)>0 || !payoutBankAccount || !payoutAccountName || escrowActionBusy}>
                          Tạo lệnh rút doanh thu
                        </button>
                      </form>
                      <div className="callout"><Info size={16}/> Phiên bản hiện tại tạo lệnh và ghi nhận chứng từ sau khi chuyển khoản. API chi tiền tự động chưa được kết nối với MBBank.</div>
                    </section>

                    <section className="wallet-panel admin-sepay-activity">
                      <div className="row-between">
                        <div><div className="eyebrow">GIAO DỊCH TIỀN VÀO</div><h3>SePay · Tài khoản nhận</h3></div>
                        <span className={adminData.platform_settings[0]?.deposits_enabled ? "admin-payment-status is-on" : "admin-payment-status"}>{adminData.platform_settings[0]?.deposits_enabled ? "Đang bật" : "Đang khóa"}</span>
                      </div>
                      <div className="admin-sepay-stats">
                        <div><small>Phiếu nạp đã xác nhận</small><b>{money(adminData.finance_overview?.confirmed_wallet_topups || 0)}</b></div>
                        <div><small>Phiếu nạp chờ xử lý</small><b>{money(adminData.finance_overview?.pending_wallet_topups || 0)}</b></div>
                        <div><small>Sự kiện tiền vào SePay</small><b>{money(adminData.finance_overview?.sepay_inbound_recorded || 0)}</b></div>
                        <div><small>Giao dịch cần đối soát</small><b>{Number(adminData.finance_overview?.sepay_unmatched_count || 0)}</b></div>
                      </div>
                      {adminData.bank_transactions.length ? (
                        <div className="admin-payment-event-list">
                          {adminData.bank_transactions.slice(0,8).map(row=>(
                            <article key={row.sepay_transaction_id}>
                              <div><b>{money(row.transfer_amount)} · {row.transfer_content || "Không có nội dung"}</b><small>{row.reference_code || ("SePay #" + row.sepay_transaction_id)} · {row.received_at ? new Date(row.received_at).toLocaleString("vi-VN") : "Không rõ thời gian"}</small></div>
                              <span className={"admin-event-state " + (row.status==="matched"?"success":row.status==="unmatched"?"warning":"danger")}>{row.status==="matched"?"Đã khớp":row.status==="unmatched"?"Chưa khớp":row.status==="amount_mismatch"?"Sai số tiền":row.status==="account_mismatch"?"Sai tài khoản":row.status}</span>
                            </article>
                          ))}
                        </div>
                      ) : <div className="empty">Chưa có sự kiện giao dịch SePay trong hệ thống.</div>}
                      <button type="button" className="admin-payment-link" onClick={()=>openAdminSection("deposits")}>Mở danh sách phiếu nạp <ChevronRight size={15}/></button>
                    </section>
                  </div>

                  <section className="wallet-panel admin-platform-withdrawals">
                    <div className="row-between"><div><div className="eyebrow">LỊCH SỬ RÚT DOANH THU SÀN</div><h3>Các lệnh rút về chủ sàn</h3></div><small>{adminData.platform_withdrawals.length} lệnh</small></div>
                    {adminData.platform_withdrawals.length ? (
                      <div className="admin-list">
                        {adminData.platform_withdrawals.map(row=>(
                          <article className="order" key={row.id}>
                            <div>
                              <b>{row.request_code} · {money(row.amount)}</b>
                              <p>{row.bank_code} · •••• {String(row.bank_account || "").slice(-4)} · {row.account_name}</p>
                              <small>{row.status==="pending"?"Chờ chuyển khoản":row.status==="processing"?"Đang xử lý":row.status==="paid"?"Đã rút":row.status==="rejected"?"Đã từ chối":row.status==="failed"?"Chuyển khoản thất bại":row.status==="reconcile_required"?"Cần đối soát":"Đã hủy"} · {new Date(row.created_at).toLocaleString("vi-VN")}</small>
                              {row.provider_reference && <small style={{display:"block"}}>Mã giao dịch: {row.provider_reference}</small>}
                              {row.admin_note && <small style={{display:"block"}}>Ghi chú: {row.admin_note}</small>}
                              {row.proof_url && <a className="admin-proof-preview" href={row.proof_url} target="_blank" rel="noreferrer"><img src={row.proof_url} alt="Chứng từ rút doanh thu sàn"/>Xem chứng từ</a>}
                            </div>
                            {row.status==="pending" && <div className="admin-actions withdrawal-proof-actions">
                              <label className="admin-payout-upload">
                                <span><ImageIcon size={16}/> {platformWithdrawalProofFiles[row.id]?.name || "Tải chứng từ chuyển khoản"}</span>
                                <input type="file" accept="image/jpeg,image/png,image/webp" disabled={escrowActionBusy} onChange={event=>{
                                  const picked=event.target.files?.[0] || null;
                                  if(!picked) return;
                                  if(!["image/jpeg","image/png","image/webp"].includes(picked.type) || picked.size>5*1024*1024){
                                    setNotice("Ảnh chứng từ phải là JPG, PNG hoặc WEBP và không quá 5 MB.");event.target.value="";return;
                                  }
                                  setPlatformWithdrawalProofFiles(current=>({...current,[row.id]:picked}));
                                }}/>
                              </label>
                              <button className="primary" type="button" disabled={!platformWithdrawalProofFiles[row.id] || escrowActionBusy} onClick={()=>adminCompletePlatformWithdrawal(row)}>Xác nhận đã rút</button>
                              <button type="button" onClick={()=>adminRejectPlatformWithdrawal(row)}>Hủy lệnh</button>
                            </div>}
                          </article>
                        ))}
                      </div>
                    ) : <div className="empty">Chưa có lệnh rút doanh thu sàn.</div>}
                  </section>

                  <div className="admin-payments-footnote">
                    <b>Nguyên tắc hạch toán:</b> Phần 95% của người bán được ghi vào ví thành viên; 5% hoa hồng và khoản phạt thực thu mới là doanh thu sàn. Tiền đang giữ hoặc số dư thành viên không thể rút bằng chức năng này.
                  </div>
                </div>
              ) : adminSection==="revenue" ? (
                <div className="admin-revenue-page">
                  <div className="admin-revenue-cards">
                    <article>
                      <span>TỔNG DOANH THU SÀN ĐÃ THỰC THU</span>
                      <strong>{money(adminData.revenue_summary?.total_platform_revenue || 0)}</strong>
                      <small>Gồm hoa hồng giao dịch và tiền phạt đã thu; không tính phần công nợ chưa thu.</small>
                    </article>
                    <article>
                      <span>HOA HỒNG GIAO DỊCH</span>
                      <strong>{money(adminData.revenue_summary?.total_commission_revenue || 0)}</strong>
                      <small>Khoản phí 5% từ các đơn được quyết toán thành công.</small>
                    </article>
                    <article>
                      <span>PHÍ PHẠT ĐÃ THU CHO SÀN</span>
                      <strong>{money(adminData.revenue_summary?.total_collected_penalties || 0)}</strong>
                      <small>Gồm khoản phạt 5% thu từ thành viên vi phạm.</small>
                    </article>
                    <article>
                      <span>TỔNG PHÍ PHẠT ĐÃ GHI NHẬN</span>
                      <strong>{money(adminData.revenue_summary?.total_penalties || 0)}</strong>
                      <small>Đã thu: {money(adminData.revenue_summary?.total_collected_penalties || 0)} · Còn phải thu: {money(adminData.revenue_summary?.total_outstanding_penalties || 0)}.</small>
                    </article>
                  </div>
                </div>
              ) : adminSection==="profiles" ? <>
                 <section className="admin-member-directory-search">
                    <div><div className="eyebrow">QUẢN LÝ TÀI KHOẢN</div><h3>Danh sách thành viên</h3><small>{filteredAdminMembers.length} / {adminData.profiles.filter(row=>row.role!=="admin").length} thành viên</small></div>
                    <label><Search size={17}/><input type="search" value={memberDirectorySearch} onChange={e=>setMemberDirectorySearch(e.target.value)} placeholder="Tìm mã thành viên, tên, email, SĐT, Zalo..."/>{memberDirectorySearch&&<button type="button" onClick={()=>setMemberDirectorySearch("")}>Xóa</button>}</label>
                  </section>
                  {selectedMember && <section className="wallet-panel admin-member-detail">
                   <div className="row-between">
                     <div>
                        <div className="eyebrow">HỒ SƠ THÀNH VIÊN · LỊCH SỬ TẬP TRUNG</div>
                        <h3>{selectedMember.full_name || "Thành viên CHỢGAME"}</h3>
                        <div className="member-dossier-identity">
                          <span><b>Mã thành viên:</b> <code>{selectedMember.member_code || "Đang cập nhật"}</code></span>
                          <span><b>Email đăng nhập:</b> <code>{selectedMember.email || "Không có email"}</code></span>
                          <span className={selectedMember.email_confirmed_at?"verified":"unverified"}>{selectedMember.email_confirmed_at?"Email đã xác thực":"Email chưa xác thực"}</span>
                        </div>
                      </div>
                     <button type="button" onClick={()=>{setSelectedMember(null);setMemberActivity(null);setMemberActivitySelectedTicketId(null);}}>Đóng hồ sơ</button>
                   </div>
                   <div className="member-dossier-contact-grid">
                     <p><b>Số điện thoại:</b> {selectedMember.phone || "Chưa cập nhật"}</p>
                     <p><b>Zalo:</b> {selectedMember.zalo_phone || "Chưa cập nhật"}</p>
                     <p><b>Ngân hàng:</b> {selectedMember.bank_name || "Chưa cập nhật"}</p>
                     <p><b>Số tài khoản:</b> {selectedMember.bank_account || "Chưa cập nhật"}</p>
                     <p><b>Chủ tài khoản:</b> {selectedMember.bank_holder || "Chưa cập nhật"}</p>
                     <p><b>Ngày tham gia:</b> {selectedMember.created_at ? new Date(selectedMember.created_at).toLocaleString("vi-VN") : "Không rõ"}</p>
                     <p><b>Lần đăng nhập gần nhất:</b> {selectedMember.last_sign_in_at ? new Date(selectedMember.last_sign_in_at).toLocaleString("vi-VN") : "Chưa có dữ liệu"}</p>
                   </div>
                   <div className="member-dossier-tabs">
                     {[
                       ["overview","Tổng quan"],["orders","Đơn hàng"],["listings","Tin đăng"],
                       ["activity","Đấu giá · Chat"],["finance","Nạp · Rút · Ví"],
                       ["penalties","Vi phạm"],["support","Chăm sóc KH"],["notifications","Thông báo"]
                     ].map(([key,label])=><button type="button" key={key} className={memberActivityTab===key?"active":""} onClick={async()=>{
                       setMemberActivityTab(key);
                       if(key==="support" && !memberActivitySelectedTicketId && memberActivity?.support_tickets?.[0]?.id){
                         const ticketId=memberActivity.support_tickets[0].id;
                         setMemberActivitySelectedTicketId(ticketId);
                         await loadSupportMessages(ticketId);
                       }
                     }}>{label}</button>)}
                   </div>
                   {memberActivityLoading ? <div className="empty">Đang tải toàn bộ lịch sử của thành viên...</div>
                    : !memberActivity ? <div className="empty">Chưa tải được dữ liệu lịch sử. Đóng hồ sơ rồi mở lại để thử.</div>
                    : memberActivityTab==="overview" ? (
                      <div className="member-dossier-overview">
                        <div className="member-dossier-stat-grid">
                          <article><small>ĐƠN HÀNG</small><strong>{memberActivity.orders?.length || 0}</strong></article>
                          <article><small>TIN ĐĂNG</small><strong>{memberActivity.products?.length || 0}</strong></article>
                          <article><small>PHIÊN ĐẤU GIÁ</small><strong>{memberActivity.auctions?.length || 0}</strong></article>
                          <article><small>TIN NHẮN ĐƠN</small><strong>{memberActivity.order_messages?.length || 0}</strong></article>
                          <article><small>PHIẾU NẠP</small><strong>{memberActivity.deposits?.length || 0}</strong></article>
                          <article><small>YÊU CẦU RÚT</small><strong>{memberActivity.withdrawals?.length || 0}</strong></article>
                          <article><small>HỘI THOẠI CSKH</small><strong>{memberActivity.support_tickets?.length || 0}</strong></article>
                          <article><small>KHOẢN VI PHẠM</small><strong>{memberActivity.penalties?.length || 0}</strong></article>
                          <article><small>THÔNG BÁO</small><strong>{memberActivity.notifications?.length || 0}</strong></article>
                        </div>
                        <div className="member-dossier-balance-grid">
                          <article><small>SỐ DƯ KHẢ DỤNG</small><strong>{money(memberActivity.wallet?.available_balance)}</strong></article>
                          <article><small>TIỀN ĐANG GIỮ</small><strong>{money(memberActivity.wallet?.held_balance)}</strong></article>
                          <article><small>CHỜ RÚT</small><strong>{money(memberActivity.wallet?.withdrawal_pending_balance)}</strong></article>
                        </div>
                        <div className="callout">Hồ sơ này gom dữ liệu theo một tài khoản: mã thành viên, email đăng nhập, tin đăng, đơn mua/bán, đấu giá, chat, nạp/rút, biến động ví, phí phạt, phân xử, CSKH và thông báo.</div>
                      </div>
                    ) : memberActivityTab==="orders" ? (
                      <div className="member-dossier-record-list">
                        <h4>Lịch sử đơn hàng ({memberActivity.orders?.length || 0})</h4>
                        {(memberActivity.orders||[]).length ? memberActivity.orders.map(row=><article className="order dossier-record" key={row.id}>
                          <div><b>{row.order_code || row.id} · {row.game_name}</b><p>{row.role==="buyer"?"Vai trò: Người mua":"Vai trò: Người bán"} · {row.counterparty_name || "Đối tác"} · {money(row.amount)}</p>
                            <small>{row.status} · {row.escrow?.status || "Chưa có giữ tiền"} · {new Date(row.created_at).toLocaleString("vi-VN")}</small>
                            {row.escrow && <small style={{display:"block"}}>Người mua: {row.escrow.buyer_confirmed?"Đã xác nhận":"Chưa xác nhận"} · Người bán: {row.escrow.seller_confirmed?"Đã xác nhận":"Chưa xác nhận"}</small>}
                          </div>
                          <button type="button" onClick={()=>{setAdminSection("orders");setSelectedAdminOrder(row);}}>Mở đơn</button>
                        </article>) : <div className="empty">Thành viên chưa có đơn hàng.</div>}
                      </div>
                    ) : memberActivityTab==="listings" ? (
                       <div className="member-dossier-record-list">
                         <h4>Lịch sử tin đăng ({memberActivity.products?.length || 0})</h4>
                         {(memberActivity.products||[]).length ? memberActivity.products.map(row=><article className="order dossier-record" key={row.id}>
                           <div><b>{row.product_code} · {row.game_name}</b>
                             <p>{row.listing_type==="auction"?"Đấu giá":"Giá cố định"} · {money(row.price)} · {row.status}</p>
                             <small>Đăng lúc: {row.created_at?new Date(row.created_at).toLocaleString("vi-VN"):"—"} · {row.image_count||0} ảnh</small>
                             {row.rejection_reason&&<small className="dossier-warning-text">Lý do từ chối: {row.rejection_reason}</small>}
                             {row.deletion_reason&&<small className="dossier-warning-text">Lý do gỡ: {row.deletion_reason}</small>}
                             <p>{row.description||"Không có mô tả"}</p>
                           </div>
                           <button type="button" onClick={()=>{const product=adminData.products.find(item=>item.id===row.id);if(product)openAdminProduct(product);else setNotice("Tin đăng đã lưu trữ hoặc không còn trong kho hiện tại.");}}>Xem tin</button>
                         </article>) : <div className="empty">Thành viên chưa đăng tin nào.</div>}
                       </div>
                     ) : memberActivityTab==="activity" ? (
                       <div className="member-dossier-activity">
                         <section className="member-dossier-record-list">
                           <h4>Lịch sử tham gia đấu giá ({memberActivity.auctions?.length || 0})</h4>
                           {(memberActivity.auctions||[]).length ? memberActivity.auctions.map(row=><article className="order dossier-record" key={row.auction_id}>
                             <div><b>{row.product_code} · {row.game_name}</b>
                               <p>{row.member_role==="seller"?"Người đăng phiên":"Người tham gia trả giá"} · {row.status}</p>
                               <small>Giá hiện tại: {money(row.current_price)} · Lượt trả: {row.bid_count}</small>
                               <small>Bắt đầu: {row.started_at?new Date(row.started_at).toLocaleString("vi-VN"):"Chưa bắt đầu"} · Kết thúc: {row.ended_at?new Date(row.ended_at).toLocaleString("vi-VN"):row.ends_at?new Date(row.ends_at).toLocaleString("vi-VN"):"Chưa kết thúc"}</small>
                               {(row.member_bids||[]).length>0&&<small>Các mức trả của thành viên: {row.member_bids.map(bid=>money(bid.amount)).join(" · ")}</small>}
                             </div>
                           </article>) : <div className="empty">Chưa có hoạt động đấu giá.</div>}
                         </section>
                         <section className="member-dossier-record-list">
                           <h4>Chat trong đơn hàng ({memberActivity.order_messages?.length || 0} tin)</h4>
                           {(memberActivity.order_messages||[]).length ? <div className="support-messages member-dossier-unified-messages">
                             {memberActivity.order_messages.map(message=><article className={"support-message "+(message.sender_id===selectedMember.user_id?"theirs":"mine")} key={message.id}>
                               <small>{message.sender_name|| (message.sender_id===selectedMember.user_id?"Thành viên":"Đối tác")} · {message.order_code} · {new Date(message.created_at).toLocaleString("vi-VN")}</small>
                               <p>{message.body}</p>
                             </article>)}
                           </div> : <div className="empty">Chưa có tin nhắn trong đơn hàng.</div>}
                         </section>
                         {(memberActivity.blocked_order_messages||[]).length>0&&<section className="member-dossier-record-list">
                           <h4>Tin nhắn bị hệ thống chặn ({memberActivity.blocked_order_messages.length})</h4>
                           {memberActivity.blocked_order_messages.map(item=><article className="order dossier-record" key={item.id}>
                             <div><b>{item.order_code}</b><p>{item.attempted_body}</p><small>{item.block_reason} · {new Date(item.created_at).toLocaleString("vi-VN")}</small></div>
                           </article>)}
                         </section>}
                       </div>
                     ) : memberActivityTab==="penalties" ? (
                       <div className="member-dossier-record-list">
                         <h4>Khoản phạt gắn với tài khoản ({memberActivity.penalties?.length || 0})</h4>
                         {(memberActivity.penalties||[]).length ? memberActivity.penalties.map(row=><article className="order dossier-record" key={row.id}>
                           <div><b>{row.penalty_type} · {money(row.penalty_amount)}</b>
                             <p>{row.reason}</p>
                             <small>Cơ sở tính: {money(row.base_amount)} · Đã thu: {money(row.collected_amount)} · Còn thiếu: {money(row.outstanding_amount)}</small>
                             <small>{row.status} · {new Date(row.created_at).toLocaleString("vi-VN")}</small>
                           </div>
                         </article>) : <div className="empty">Thành viên chưa có khoản phạt.</div>}
                         <h4>Lịch sử phân xử / vi phạm ({memberActivity.moderation_cases?.length || 0})</h4>
                         {(memberActivity.moderation_cases||[]).length ? memberActivity.moderation_cases.map(row=><article className="order dossier-record" key={row.id}>
                           <div><b>{row.order_code} · {row.case_type} · {row.status}</b>
                             <p>{row.resolution_note||"Không có ghi chú phân xử."}</p>
                             <small>Bên chịu trách nhiệm: {row.defaulting_party||"Chưa xác định"} · Phạt: {money(row.penalty_amount)} · Hoàn: {money(row.refund_amount)}</small>
                             <small>Mở: {new Date(row.opened_at).toLocaleString("vi-VN")} · Kết thúc: {row.resolved_at?new Date(row.resolved_at).toLocaleString("vi-VN"):"Chưa kết thúc"}</small>
                           </div>
                         </article>) : <div className="empty">Chưa có hồ sơ phân xử.</div>}
                         <h4>Sự kiện kiểm duyệt ({memberActivity.moderation_events?.length || 0})</h4>
                         {(memberActivity.moderation_events||[]).map(item=><article className="order dossier-record" key={item.id}>
                           <div><b>{item.order_code} · {item.event_type}</b><p>{item.note||"Không có ghi chú."}</p><small>{new Date(item.created_at).toLocaleString("vi-VN")}</small></div>
                         </article>)}
                       </div>
                     ) : memberActivityTab==="finance" ? (
                      <div className="member-dossier-finance">
                        <div className="member-dossier-balance-grid">
                          <article><small>SỐ DƯ KHẢ DỤNG</small><strong>{money(memberActivity.wallet?.available_balance)}</strong></article>
                          <article><small>ĐANG GIỮ CHO ĐƠN</small><strong>{money(memberActivity.wallet?.held_balance)}</strong></article>
                          <article><small>CHỜ RÚT</small><strong>{money(memberActivity.wallet?.withdrawal_pending_balance)}</strong></article>
                        </div>
                        <h4>Lịch sử nạp tiền ({memberActivity.deposits?.length || 0})</h4>
                        {(memberActivity.deposits||[]).length ? memberActivity.deposits.map(row=><article className="order dossier-record" key={row.id} data-focused={memberActivityFocusId===row.id?"true":undefined}>
                          <div><b>{row.request_code || row.id} · {money(row.amount)} · {row.status==="confirmed"?"ĐÃ CỘNG VÍ":row.status==="reported"?"ĐÃ BÁO CHUYỂN · CHỜ KIỂM TRA":row.status==="pending"?"CHƯA BÁO CHUYỂN":row.status}</b>
                            <p>{row.transfer_content || "Không có nội dung chuyển khoản"} · {row.payer_full_name || "Chưa có tên người chuyển"}</p>
                            <small>Tạo: {new Date(row.created_at).toLocaleString("vi-VN")} · Báo chuyển: {row.reported_at?new Date(row.reported_at).toLocaleString("vi-VN"):"Chưa báo"} · Xác nhận: {row.confirmed_at?new Date(row.confirmed_at).toLocaleString("vi-VN"):"Chưa xác nhận"}</small>
                            {row.provider_reference && <small style={{display:"block"}}>Mã đối soát: {row.provider_reference}</small>}
                            {row.admin_note && <small style={{display:"block"}}>Ghi chú: {row.admin_note}</small>}
                          </div>
                        </article>) : <div className="empty">Chưa có phiếu nạp.</div>}
                        <h4>Lịch sử rút tiền ({memberActivity.withdrawals?.length || 0})</h4>
                        {(memberActivity.withdrawals||[]).length ? memberActivity.withdrawals.map(row=><article className="order dossier-record" key={row.id} data-focused={memberActivityFocusId===row.id?"true":undefined}>
                          <div><b>{row.request_code || row.id} · {money(row.amount)} · {row.status==="pending"?"CHƯA DUYỆT":row.status==="approved"?"ĐÃ DUYỆT · CHỜ CHUYỂN":row.status==="paid"?"ĐÃ CHUYỂN TIỀN":row.status}</b>
                            <p>{row.bank_name} · {row.bank_account} · {row.bank_holder}</p>
                            <small>Gửi: {new Date(row.created_at).toLocaleString("vi-VN")} · Duyệt: {row.approved_at?new Date(row.approved_at).toLocaleString("vi-VN"):"Chưa duyệt"} · Chuyển: {row.processed_at?new Date(row.processed_at).toLocaleString("vi-VN"):"Chưa hoàn tất"}</small>
                            {row.provider_reference && <small style={{display:"block"}}>Mã giao dịch: {row.provider_reference}</small>}
                            {row.admin_note && <small style={{display:"block"}}>Ghi chú: {row.admin_note}</small>}
                          </div>
                        </article>) : <div className="empty">Chưa có yêu cầu rút tiền.</div>}
                        <h4>Biến động ví ({memberActivity.wallet_ledger?.length || 0})</h4>
                        {(memberActivity.wallet_ledger||[]).length ? memberActivity.wallet_ledger.map(row=><article className="order dossier-record" key={row.id}>
                          <div><b>{row.description || row.entry_type} · {money(row.amount)}</b><p>{row.direction} · Khả dụng sau giao dịch: {money(row.available_after)} · Đang giữ: {money(row.held_after)}</p><small>{new Date(row.created_at).toLocaleString("vi-VN")}</small></div>
                        </article>) : <div className="empty">Chưa có biến động ví.</div>}
                      </div>
                    ) : memberActivityTab==="support" ? (
                      <div className="member-dossier-support-unified">
                        <div className="row-between"><div><div className="eyebrow">LỊCH SỬ CSKH · MỘT DÒNG THỜI GIAN</div><h4>Tất cả trao đổi ({memberActivity.support_timeline?.length || 0} tin nhắn)</h4></div>
                          <small>{memberActivity.support_tickets?.length || 0} phiếu hỗ trợ đã lưu</small>
                        </div>
                        <p className="muted">Toàn bộ tin nhắn của tài khoản được xếp theo thời gian liên tục. Mỗi tin nhắn vẫn ghi mã phiếu để tra cứu và trả lời đúng nội dung.</p>
                        <div className="support-messages member-dossier-unified-messages">
                          {(memberActivity.support_timeline||[]).map(message=>{
                            const ticket=(memberActivity.support_tickets||[]).find(row=>row.id===message.ticket_id);
                            const canReply=["open","answered"].includes(ticket?.status);
                            return <article key={message.id} className={"support-message "+(message.sender_role==="admin"?"mine":"theirs")} data-focused={memberActivityFocusId===message.ticket_id?"true":undefined}>
                              <small>{message.sender_role==="admin"?"CHỢGAME":"Thành viên"} · {message.ticket_code} · {new Date(message.created_at).toLocaleString("vi-VN")}</small>
                              <p>{message.body}</p>
                              {message.attachment_url && <a className="support-attachment-link" href={message.attachment_url} target="_blank" rel="noreferrer"><img src={message.attachment_url} alt={message.attachment_name || "Ảnh đính kèm"}/><span><ImageIcon size={14}/> {message.attachment_name || "Mở ảnh"}</span></a>}
                              {canReply && <button type="button" className="support-timeline-reply" onClick={()=>{setMemberActivitySelectedTicketId(ticket.id);setSupportTicketId(ticket.id);setSupportReply("");setSupportReplyAttachment(null);}}>Trả lời phiếu {ticket.ticket_code}</button>}
                            </article>;
                          })}
                          {!(memberActivity.support_timeline||[]).length && <div className="empty">Chưa có tin nhắn CSKH nào được lưu cho tài khoản này.</div>}
                        </div>
                        <div className="member-dossier-open-support">
                          <h4>Phiếu còn đang xử lý</h4>
                          {(memberActivity.support_tickets||[]).filter(ticket=>["open","answered"].includes(ticket.status)).length
                            ? (memberActivity.support_tickets||[]).filter(ticket=>["open","answered"].includes(ticket.status)).map(ticket=><button type="button" key={ticket.id} className={"support-ticket-card "+(memberActivitySelectedTicketId===ticket.id?"selected":"")} onClick={()=>{setMemberActivitySelectedTicketId(ticket.id);setSupportTicketId(ticket.id);setSupportReply("");setSupportReplyAttachment(null);}}>
                              <div className="row-between"><b>{ticket.ticket_code}</b><span className="support-status answered">Đang xử lý</span></div>
                              <strong>{ticket.subject}</strong><small>{ticket.unread_count || 0} tin chưa đọc</small>
                            </button>)
                            : <div className="empty">Không có phiếu CSKH nào đang chờ Admin phản hồi.</div>}
                        </div>
                        {memberActivitySelectedTicketId ? (()=> {
                          const ticket=(memberActivity.support_tickets||[]).find(row=>row.id===memberActivitySelectedTicketId);
                          return ticket && ["open","answered"].includes(ticket.status) ? <div className="member-dossier-reply">
                            <div className="row-between"><div><div className="eyebrow">ĐANG TRẢ LỜI</div><b>{ticket.ticket_code} · {ticket.subject}</b></div><button type="button" onClick={()=>setMemberActivitySelectedTicketId(null)}>Đóng</button></div>
                            {supportReplyComposer("Nhập phản hồi cho thành viên này...","Gửi phản hồi")}
                          </div> : <div className="callout">Phiếu đã kết thúc. Toàn bộ nội dung cũ vẫn hiển thị trong dòng thời gian ở trên.</div>;
                        })() : null}
                      </div>
                    ) : (
                      <div className="member-dossier-record-list">
                        <h4>Thông báo gắn với tài khoản ({memberActivity.notifications?.length || 0})</h4>
                        {(memberActivity.notifications||[]).length ? memberActivity.notifications.map(item=><button type="button" key={item.id} className={"notification-page-item "+(!item.read_at?"unread":"")}
                          data-focused={memberActivityFocusId===item.reference_id?"true":undefined}
                          onClick={()=>openMemberActivityNotification(item)}>
                          <span className="notification-page-icon"><Bell size={17}/></span>
                          <span><b>{item.title}</b><small>{item.body}</small><time>{new Date(item.created_at).toLocaleString("vi-VN")}</time></span><ChevronRight size={17}/>
                        </button>) : <div className="empty">Thành viên chưa có thông báo.</div>}
                      </div>
                    )}
                 </section>}
                 {adminErrors.profiles ? <div className="empty">Không tải được danh sách thành viên: {adminErrors.profiles}</div>
                   : filteredAdminMembers.length ? <div className="admin-list">{filteredAdminMembers.map(row=><article className="order admin-member-row" key={row.user_id} onClick={()=>openAdminMember(row)} role="button" tabIndex={0} onKeyDown={e=>{if(e.key==="Enter"||e.key===" "){e.preventDefault();openAdminMember(row);}}}><div><b>{row.full_name||"Chưa cập nhật tên"}</b><p><code>{row.member_code||"Chưa cấp mã"}</code> · {row.phone||"Chưa có SĐT"}</p><small className="admin-member-email">{row.email||"Không có email đăng nhập"}</small><small>{row.email_confirmed_at ? "Đã xác thực email" : "Chưa xác thực email"} · Vai trò: {row.role||"user"} · Bấm để xem chi tiết</small></div><div className="admin-actions" onClick={e=>e.stopPropagation()}><button type="button" onClick={()=>openAdminMember(row)}>Xem hồ sơ</button>{row.user_id===user?.id ? <span className="muted">Tài khoản Admin hiện tại</span> : !row.email_confirmed_at ? <span className="muted">Chờ xác thực tài khoản Google</span> : <button onClick={()=>{if(window.confirm((row.role==="admin"?"Hạ quyền quản trị":"Cấp quyền quản trị")+" cho tài khoản này?"))adminUpdate("profiles",row.user_id,{role:row.role==="admin"?"user":"admin"});}}>{row.role==="admin"?"Hạ quyền Admin":"Cấp quyền Admin"}</button>}</div></article>)}</div>
                   : <div className="empty">{memberDirectorySearch?"Không tìm thấy thành viên phù hợp với từ khóa này.":"Chưa có thành viên nào."}</div>}
               </>
              : adminSection==="products" ? (adminErrors.products || adminErrors.completed_products) ? <div className="empty">Không tải được kho sản phẩm: {adminErrors.products || adminErrors.completed_products}</div> : <>
                {renderAdminStatusTabs("products",adminProductRows)}
                {filterAdminRows("products",adminProductRows).length ? <div className="admin-list">{filterAdminRows("products",adminProductRows).map(row=>{
                  const imageList=Array.isArray(row.image_urls)?row.image_urls.filter(Boolean).map(productImageUrl):[];
                  if (row.archive_status === "completed") return <article className="order admin-product-row completed-product-row" key={row.order_id}>
                    <div className="admin-product-preview">{imageList[0] ? <img src={imageList[0]} alt="Ảnh sản phẩm hoàn tất"/> : <div className="admin-product-no-image"><ImageIcon size={20}/><small>Không có ảnh</small></div>}</div>
                    <div className="admin-product-summary">
                      <b>{row.product_code||row.product_id} · {row.game_name||"Sản phẩm"}</b>
                      <p>{money(row.price ?? row.order_amount)} · <span className="support-status answered">ĐÃ HOÀN TẤT</span></p>
                      <small>Mã đơn: {row.order_code||row.order_id} · Hoàn tất: {row.completed_at?new Date(row.completed_at).toLocaleString("vi-VN"):""}</small>
                      <small>Người mua: {row.buyer_name||"Chưa cập nhật"} · Người bán: {row.seller_name||"Chưa cập nhật"}</small>
                      <small>{imageList.length} ảnh đã lưu trong hồ sơ giao dịch</small>
                    </div>
                    <div className="admin-actions"><button type="button" className="primary" onClick={()=>openCompletedProduct(row)}><Eye size={15}/> Xem hồ sơ hoàn tất</button></div>
                  </article>;

                  const seller=adminData.profiles.find(person=>person.user_id===row.seller_id);
                  return <article className="order admin-product-row" key={row.id}>
                    <div className="admin-product-preview">{imageList[0] ? <img src={imageList[0]} alt="Ảnh sản phẩm" /> : <div className="admin-product-no-image"><ImageIcon size={20}/><small>Chưa có ảnh</small></div>}</div>
                    <div className="admin-product-summary">
                      <b>{row.product_code||row.id} · {row.game_name||"Chưa có tên game"}</b>
                      <p>{money(row.price)} · <span className={"support-status "+(row.status==="pending"?"open":row.status==="approved"?"answered":"closed")}>{row.status==="pending"?"CHỜ DUYỆT":row.status==="approved"?"ĐÃ DUYỆT":row.status==="rejected"?"ĐÃ TỪ CHỐI":row.status==="sold"?"ĐANG GIAO DỊCH":row.status==="removed"?"ĐÃ XÓA":row.status==="hidden"?"ĐÃ ẨN":row.status}</span></p>
                      <small>Người đăng: {seller?.full_name||"Chưa cập nhật"}</small>
                      <small>{imageList.length} ảnh · Đăng lúc {row.created_at?new Date(row.created_at).toLocaleString("vi-VN"):"Không rõ"}</small>
                      <p className="admin-product-description">{row.description||"Chưa có mô tả"}</p>
                    </div>
                    <div className="admin-actions">
                      <button type="button" className="primary" onClick={()=>openAdminProduct(row)}><Eye size={15}/> Xem chi tiết</button>
                      {row.status==="pending" ? <span className="muted">Chờ kiểm duyệt</span> : null}
                    </div>
                  </article>;
                })}</div> : <div className="empty">{adminStatusFilter==="completed"?"Chưa có sản phẩm nào hoàn tất giao dịch.":"Không có tin đăng trong mục này."}</div>}
              </>
              : adminSection==="orders" ? adminErrors.orders ? <div className="empty">Không tải được đơn hàng: {adminErrors.orders}</div> : <>
                {renderAdminStatusTabs("orders",adminData.orders)}
                {filterAdminRows("orders",adminData.orders).length ? <div className="admin-list admin-order-list">{filterAdminRows("orders",adminData.orders).map(order=>{
                  const escrow=adminData.order_escrows.find(x=>x.order_id===order.id);
                  const product=adminData.products.find(x=>x.id===order.product_id);
                  const cover=product?.image_urls?.[0]?productImageUrl(product.image_urls[0]):"";
                  return <article className="order admin-order-row" key={order.id}>
                    <div className="admin-order-cover">{cover?<img src={cover} alt={order.game_name}/>:<Package size={24}/>}</div>
                    <div className="admin-order-info">
                      <div className="eyebrow">MÃ ĐƠN HÀNG</div>
                      <b className="admin-order-code">{order.order_code||("Đơn #"+order.id)}</b>
                      <h4>{order.game_name||"Sản phẩm"}</h4>
                      <p>{money(order.amount)} · <span className={"support-status "+(escrow?.status==="held"?"open":escrow?.status==="released"?"resolved":escrow?.status==="refunded"?"closed":"answered")}>{escrow?.status==="awaiting_admin_refund"?"Chờ sàn hoàn tiền":escrow?.status==="awaiting_admin_release"?"Chờ sàn chuyển người bán":escrow?.status||order.status}</span></p>
                      <small>Mã sản phẩm: {product?.product_code||"Chưa có mã"}</small>
                      <small>Người mua: {order.buyer_name||"Chưa cập nhật"}</small>
                      <small>Người bán: {order.seller_name||"Chưa cập nhật"}</small>
                      <small>{escrow?"Người mua: "+(escrow.buyer_confirmed?"Đã xác nhận":"Chưa xác nhận")+" · Người bán: "+(escrow.seller_confirmed?"Đã xác nhận":"Chưa xác nhận"):"Chưa có hồ sơ giữ tiền"}</small>
                      <small>{order.created_at?new Date(order.created_at).toLocaleString("vi-VN"):""}</small>
                    </div>
                    <div className="admin-actions">
                      <button type="button" className="primary" onClick={()=>{setSelectedAdminOrder({...order,escrow});setOrderAdminReason("");setTimeoutAdminReason("");setViolationDefaultingParty("");setTimeoutDefaultingParty("");loadOrderChat(order.id,true);}}><Eye size={15}/> {escrow?.status==="held"?"Mở chat bàn giao":escrow?.status==="awaiting_admin_release"?"Xem chat & xác nhận":"Mở lịch sử chat"}</button>
                      {escrow&&escrow.status==="awaiting_admin_release"&&<button onClick={()=>{setAdminSection("escrows");setAdminStatusFilter("all");loadAdminData();}}>Mở mục chuyển tiền</button>}
                      {escrow&&escrow.status==="held"&&<button onClick={()=>adminRefundEscrow(escrow)}>Hoàn tiền sớm</button>}
                    </div>
                  </article>;
                })}</div> : <div className="empty">{adminStatusFilter==="handover"?"Hiện không có đơn nào đang chat và chờ bàn giao. Khi người mua thanh toán, đơn sẽ tự xuất hiện tại đây để Admin theo dõi.":adminStatusFilter==="awaiting_admin_release"?"Chưa có đơn nào mà cả hai bên đã xác nhận và đang chờ Admin quyết toán.":adminStatusFilter==="disputed"?"Hiện không có đơn tranh chấp cần xử lý.":"Không có đơn hàng trong mục này."}</div>}
              </>
              : adminSection==="auctions" ? (
                <div className="admin-auction-workspace">
                  <div className="admin-auction-head">
                    <div>
                      <div className="eyebrow">THEO DÕI PHIÊN & ĐƠN TRÚNG ĐẤU GIÁ</div>
                      <h3>Đấu giá đang hoạt động và lịch sử chốt phiên</h3>
                      <p>Theo dõi lượt trả giá, người đang dẫn đầu và thời gian kết thúc. Khi hết giờ, hệ thống tự tạo đơn bàn giao; đơn đó vẫn được xử lý ở mục Đơn hàng mua bán.</p>
                    </div>
                    <button type="button" onClick={loadAdminAuctions} disabled={adminAuctionsLoading}><RefreshCw size={15}/>{adminAuctionsLoading?"Đang tải...":"Làm mới đấu giá"}</button>
                  </div>
                  {adminAuctionsError ? <div className="empty">Không tải được dữ liệu đấu giá: {adminAuctionsError}</div> : <>
                    <div className="admin-auction-metrics">
                      <div><small>ĐANG MỞ</small><b>{adminAuctions.filter(row=>["waiting_first_bid","active"].includes(row.auction_status)).length}</b></div>
                      <div><small>ĐANG CÓ LƯỢT ĐẤU</small><b>{adminAuctions.filter(row=>row.auction_status==="active").length}</b></div>
                      <div><small>CHỜ LƯỢT ĐẦU</small><b>{adminAuctions.filter(row=>row.auction_status==="waiting_first_bid").length}</b></div>
                      <div><small>ĐÃ CHỐT PHIÊN</small><b>{adminAuctions.filter(row=>row.auction_status==="ended").length}</b></div>
                    </div>
                    <div className="admin-auction-tabs">
                      {[
                        ["open","Đang mở",adminAuctions.filter(row=>["waiting_first_bid","active"].includes(row.auction_status)).length],
                        ["waiting_first_bid","Chờ lượt đầu",adminAuctions.filter(row=>row.auction_status==="waiting_first_bid").length],
                        ["active","Đang đấu",adminAuctions.filter(row=>row.auction_status==="active").length],
                        ["ended","Đã chốt",adminAuctions.filter(row=>row.auction_status==="ended").length],
                        ["cancelled","Đã hủy",adminAuctions.filter(row=>row.auction_status==="cancelled").length],
                        ["all","Tất cả",adminAuctions.length]
                      ].map(([value,label,count])=><button type="button" key={value} className={adminAuctionFilter===value?"active":""} onClick={()=>setAdminAuctionFilter(value)}>{label}<b>{count}</b></button>)}
                    </div>
                    {adminAuctionsLoading && !adminAuctions.length ? <div className="empty">Đang tải các phiên đấu giá...</div> : (() => {
                      const rows=adminAuctions.filter(row=>adminAuctionFilter==="all"
                        || (adminAuctionFilter==="open"&&["waiting_first_bid","active"].includes(row.auction_status))
                        || row.auction_status===adminAuctionFilter);
                      return rows.length ? <div className="admin-auction-list">{rows.map(row=>{
                        const isExpanded=expandedAdminAuctionId===row.auction_id;
                        const remaining=row.ends_at?new Date(row.ends_at).getTime()-auctionClockNow:null;
                        const statusLabel=row.auction_status==="waiting_first_bid"?"CHỜ LƯỢT ĐẦU TIÊN":row.auction_status==="active"?(remaining>0?"ĐANG ĐẤU GIÁ":"ĐÃ HẾT GIỜ · ĐANG CHỐT"):row.auction_status==="ended"?"ĐÃ CHỐT PHIÊN":"ĐÃ HỦY";
                        const bidHistory=Array.isArray(row.bid_history)?row.bid_history:[];
                        const linkedOrder=row.order_id?adminData.orders.find(order=>order.id===row.order_id):null;
                        return <article className="admin-auction-card" key={row.auction_id}>
                          <div className="admin-auction-cover">{row.image_urls?.[0]?<img src={productImageUrl(row.image_urls[0])} alt={row.game_name||"Ảnh sản phẩm"}/>:<Gavel size={25}/>}</div>
                          <div className="admin-auction-main">
                            <div className="admin-auction-topline"><b>{row.product_code||row.auction_id}</b><span className={"admin-auction-status "+(row.auction_status==="active"?"live":row.auction_status==="waiting_first_bid"?"waiting":row.auction_status==="ended"?"ended":"cancelled")}>{statusLabel}</span></div>
                            <h4>{row.game_name||"Sản phẩm đấu giá"}</h4>
                            <div className="admin-auction-price-grid">
                              <div><small>GIÁ KHỞI ĐIỂM</small><b>{money(row.starting_price)}</b></div>
                              <div><small>{row.bid_count>0?"GIÁ ĐANG DẪN ĐẦU":"GIÁ HIỆN TẠI"}</small><b>{money(row.current_price)}</b></div>
                              <div><small>LƯỢT TRẢ GIÁ</small><b>{row.bid_count||0}</b></div>
                            </div>
                            <div className="admin-auction-detail-line"><span>Người bán: <b>{row.seller_name||"Chưa cập nhật"}</b></span>{row.highest_bidder_name&&<span>Đang dẫn đầu: <b>{row.highest_bidder_name}</b></span>}</div>
                            <div className="admin-auction-timing">
                              <span>Bước giá: <b>{money(row.min_increment)}</b></span>
                              <span>Đếm ngược: <b>{row.countdown_minutes} phút</b></span>
                              {row.auction_status==="waiting_first_bid"&&<strong>Đồng hồ chưa chạy</strong>}
                              {row.auction_status==="active"&&<strong>{remaining>0?"Còn "+formatAuctionCountdown(remaining):"Đang chờ hệ thống chốt phiên"}</strong>}
                              {row.auction_status==="ended"&&row.ended_at&&<span>Đã chốt: <b>{new Date(row.ended_at).toLocaleString("vi-VN")}</b></span>}
                            </div>
                            <div className="admin-auction-actions">
                              <button type="button" onClick={()=>setExpandedAdminAuctionId(isExpanded?null:row.auction_id)}>{isExpanded?"Ẩn lịch sử":"Xem lượt trả giá"} <ChevronRight size={14}/></button>
                              {row.order_id&&<button type="button" className="primary" onClick={async()=>{
                                const refreshed=linkedOrder?null:await loadAdminData();
                                const order=linkedOrder||(refreshed?.orders||[]).find(item=>item.id===row.order_id);
                                if(order){
                                  const escrowRows=refreshed?.order_escrows||adminData.order_escrows;
                                  const escrow=escrowRows.find(item=>item.order_id===order.id);
                                  setSelectedAdminOrder({...order,escrow});
                                  setOrderAdminReason("");setTimeoutAdminReason("");
                                  loadOrderChat(order.id,true);
                                }else setNotice("Phiên đã chốt nhưng chưa tải được đơn bàn giao liên kết.");
                              }}><ClipboardList size={14}/> Mở đơn bàn giao{row.order_code?" · "+row.order_code:""}</button>}
                            </div>
                            {isExpanded&&<div className="admin-auction-history">
                              <div className="eyebrow">LỊCH SỬ TRẢ GIÁ · TỐI ĐA 20 LƯỢT GẦN NHẤT</div>
                              {bidHistory.length?bidHistory.map((bid,index)=><div className="admin-auction-bid-row" key={row.auction_id+"-"+index}>
                                <b>{money(bid.amount)}</b><span>{bid.bidder_name}</span><time>{bid.created_at?new Date(bid.created_at).toLocaleString("vi-VN"):""}</time>
                              </div>):<div className="admin-auction-no-bids">Chưa có ai đặt giá. Phiên sẽ chỉ bắt đầu đếm ngược khi có lượt trả giá hợp lệ đầu tiên.</div>}
                            </div>}
                          </div>
                        </article>;
                      })}</div> : <div className="empty">Không có phiên đấu giá trong mục này.</div>;
                    })()}
                  </>}
                </div>
              ) : adminSection==="escrows" ? adminErrors.order_escrows ? <div className="empty">Không tải được danh sách tiền đang giữ: {adminErrors.order_escrows}</div> : <>
                {renderAdminStatusTabs("escrows",adminData.order_escrows)}
                {filterAdminRows("escrows",adminData.order_escrows).length ? <div className="admin-list admin-escrow-list">{filterAdminRows("escrows",adminData.order_escrows).map(row=>{
                  const linkedOrder = adminData.orders.find(order => order.id === row.order_id);
                  const linkedProduct = adminData.products.find(product => product.id === linkedOrder?.product_id);
                  return <article className="order admin-escrow-row" key={row.order_id}>
                    <div className="admin-escrow-product-icon">{linkedProduct?.image_urls?.[0]
                      ? <img src={productImageUrl(linkedProduct.image_urls[0])} alt={linkedProduct.game_name || "Sản phẩm"}/>
                      : <Package size={25}/>}</div>
                    <div className="admin-escrow-info">
                      <div className="admin-escrow-identifiers">
                        <span className="eyebrow">MÃ ĐƠN HÀNG</span>
                        <b className="admin-escrow-order-code">{linkedOrder?.order_code || "Chưa có mã đơn"}</b>
                        <span className="admin-escrow-status">{row.status==="held"?"ĐANG GIỮ TIỀN":row.status==="awaiting_admin_release"?"CHỜ CỘNG VÍ NGƯỜI ĐĂNG":row.status==="awaiting_admin_refund"?"CHỜ HOÀN VÀO VÍ NGƯỜI MUA":row.status==="disputed"?"ĐANG TRANH CHẤP":row.status.toUpperCase()}</span>
                      </div>
                      <h4>{linkedProduct?.game_name || linkedOrder?.game_name || "Sản phẩm không còn hiển thị"}</h4>
                      <small>Mã sản phẩm: <strong>{linkedProduct?.product_code || "Không còn mã sản phẩm"}</strong></small>
                      <div className="admin-escrow-parties">
                        <span>Người mua: <b>{linkedOrder?.buyer_name || "Chưa cập nhật"}</b></span>
                        <span>Người bán: <b>{linkedOrder?.seller_name || "Chưa cập nhật"}</b></span>
                      </div>
                      <p className="admin-escrow-amounts">Giá trị: <b>{money(row.gross_amount)}</b> <i>·</i> Phí sàn {row.commission_percent}%: <b>{money(row.commission_amount)}</b> <i>·</i> Người bán nhận: <b>{money(row.seller_amount)}</b></p>
                      <small className="admin-escrow-confirmations">Người mua: {row.buyer_confirmed?"Đã xác nhận":"Chưa xác nhận"} · Người bán: {row.seller_confirmed?"Đã xác nhận":"Chưa xác nhận"}</small>
                      {renderAdminPayoutPanel(row)}
                      {renderAdminRefundPanel(row)}
                    </div>
                    <div className="admin-actions admin-escrow-actions">
                      {linkedOrder && <button type="button" onClick={()=>{setSelectedAdminOrder({...linkedOrder,escrow:row});setOrderAdminReason("");setTimeoutAdminReason("");setTimeoutResolution("refund_full");loadOrderChat(linkedOrder.id,true);}}><Eye size={14}/> Xem đơn / chat</button>}
                      {row.status==="awaiting_admin_release"&&<span className="admin-payout-ready-note">Chờ Admin chuyển khoản và lưu chứng từ bên trên</span>}
                      {row.status==="held"&&<button type="button" onClick={()=>adminRefundEscrow(row)}>Hoàn tiền sớm</button>}
                    </div>
                  </article>;
                })}</div> : <div className="empty">Không có giao dịch giữ tiền trong mục này.</div>}
              </>
              : adminSection==="deposits" ? adminErrors.deposit_requests ? <div className="empty">Không tải được yêu cầu nạp: {adminErrors.deposit_requests}</div> : <>
                {renderAdminStatusTabs("deposits",adminData.deposit_requests)}
                {filterAdminRows("deposits",adminData.deposit_requests).length ? <div className="admin-list">{filterAdminRows("deposits",adminData.deposit_requests).map(row=><article className="order" key={row.id}><div><b>{row.request_code||row.id} · {money(row.amount)} · {row.status==="reported"?"ĐÃ GỬI BIÊN LAI · CHỜ ĐỐI SOÁT":row.status==="confirmed"?"ĐÃ CỘNG VÍ":row.status==="rejected"?"ĐÃ TỪ CHỐI":row.status==="expired"?"ĐÃ ĐÓNG PHIẾU":"CHƯA BÁO CHUYỂN"}</b><p>{row.full_name||"Chưa cập nhật"} · {row.phone||"Chưa có SĐT"}</p><small>Nội dung QR: {row.transfer_content||"Chưa có mã"}</small><small style={{display:"block"}}>Tạo phiếu: {row.created_at?new Date(row.created_at).toLocaleString("vi-VN"):""} · Báo chuyển: {row.reported_at?new Date(row.reported_at).toLocaleString("vi-VN"):"Chưa báo"}</small>{row.provider_reference&&<small style={{display:"block"}}>Mã đối soát: {row.provider_reference}</small>}{row.admin_note&&<small style={{display:"block"}}>{row.status==="rejected"?"Lý do từ chối":"Ghi chú"}: {row.admin_note}</small>}{row.proof_url&&<a className="admin-proof-preview" href={row.proof_url} target="_blank" rel="noreferrer"><img src={row.proof_url} alt="Biên lai người dùng nạp tiền"/>Xem biên lai người nạp</a>}</div>{row.status==="reported"&&<div className="admin-actions"><button className="primary" disabled={!row.proof_path||!row.proof_url} onClick={()=>adminConfirmDeposit(row)}>Xác nhận đã nhận tiền</button><button onClick={()=>adminRejectDeposit(row)}>Từ chối · Nhập lý do</button></div>}{row.status==="pending"&&<span className="muted">{row.provider==="sepay"?"Chờ SePay gửi webhook tiền vào":"Chờ thành viên bấm “Đã chuyển khoản”"}</span>}<button type="button" className="admin-member-history-link" onClick={()=>{const member=adminData.profiles.find(person=>person.user_id===row.user_id);if(member)openAdminMember(member,{tab:"finance",focusId:row.id});else setNotice("Không tìm thấy hồ sơ thành viên.");}}>Mở hồ sơ & lịch sử</button></article>)}</div> : <div className="empty">Không có phiếu nạp trong mục này.</div>}
              </>
              : adminSection==="notifications" ? (
                <div className="wallet-panel notification-page">
                  <div className="row-between"><div><div className="eyebrow">NHẬT KÝ HOẠT ĐỘNG · TOÀN HỆ THỐNG</div><h3>Tất cả thông báo</h3><small>{notifications.length} thông báo đã tải · {adminUnreadNotifications} chưa đọc</small></div><button type="button" onClick={()=>loadNotifications("admin")}><RefreshCw size={15}/> Làm mới</button></div>
                  <p className="muted">Một dòng thời gian liên tục theo thời gian phát sinh. Chọn thông báo để mở đúng thành viên, hồ sơ giao dịch hoặc cuộc trò chuyện CSKH liên quan.</p>
                  <div className="notification-feed-actions"><button type="button" onClick={markAllNotificationsRead}><CheckCheck size={15}/> Đánh dấu tất cả đã đọc</button></div>
                  {notifications.length ? notifications.map(item=><button type="button" key={item.id} className={"notification-page-item "+(!item.read_at?"unread":"")} onClick={()=>handleNotificationOpen(item)}>
                    <span className="notification-page-icon"><Bell size={17}/></span><span><b>{item.title}</b><small>{item.body}</small><time>{new Date(item.created_at).toLocaleString("vi-VN")}</time></span><ChevronRight size={17}/>
                  </button>) : <div className="empty">Chưa có thông báo nào.</div>}
                  {adminNotificationHasMore && <button type="button" className="notification-load-more" disabled={adminNotificationLoadingMore} onClick={loadMoreAdminNotifications}>{adminNotificationLoadingMore?"Đang tải...":"Tải thêm thông báo cũ"}</button>}
                  {!adminNotificationHasMore && notifications.length>0 && <div className="notification-history-end">Đã tải hết lịch sử thông báo.</div>}
                </div>
              )  : adminSection==="support" ? (
                <div className="admin-support-layout">
                  <div className="support-ticket-list">
                    <div className="row-between"><h3>Hộp thư CSKH</h3><button type="button" onClick={loadAdminData}><RefreshCw size={15}/> Tải lại</button></div>
                    <p className="muted">Tách riêng phiếu chờ xử lý, lịch sử xác nhận và lịch sử từ chối.</p>
                    {renderAdminStatusTabs("support",[...adminData.support_tickets.filter(ticket=>["open","answered"].includes(ticket.status)),...adminData.support_archives])}
                    {filterAdminRows("support",adminData.support_tickets).filter(ticket=>["open","answered"].includes(ticket.status)).length ? filterAdminRows("support",adminData.support_tickets).filter(ticket=>["open","answered"].includes(ticket.status)).map(ticket=><button type="button" key={ticket.id} className={"support-ticket-card "+(supportTicketId===ticket.id&&!supportArchiveSelection?"selected":"")} onClick={()=>{const member=adminData.profiles.find(person=>person.user_id===ticket.user_id);if(member)openAdminMember(member,{tab:"support",ticketId:ticket.id,focusId:ticket.id});else{setSupportArchiveSelection(null);setSupportTicketId(ticket.id);loadSupportMessages(ticket.id);}}}>
                      <div className="row-between"><b>{ticket.ticket_code}</b><span className={"support-status "+ticket.status}>{ticket.status==="open"?"Mới gửi":ticket.status==="answered"&&ticket.resolution_summary?"Chờ thành viên xác nhận":"Đã phản hồi"}</span></div>
                      <strong>{ticket.subject}</strong>
                      <small>{ticket.full_name || "Thành viên"} · {ticket.phone || "Chưa có SĐT"}</small>
                      <p>{ticket.last_message || "Chưa có tin nhắn"}</p>
                      {Number(ticket.unread_count)>0 && <span className="support-unread">{ticket.unread_count} tin mới</span>}
                    </button>) : <div className="empty">Không có phản ánh nào đang chờ xử lý.</div>}
                    {["confirmed","all"].includes(adminStatusFilter) && <div className="support-archive-list">
                      <div className="eyebrow">LỊCH SỬ ĐÃ XÁC NHẬN</div>
                      {adminData.support_archives.filter(archive=>archive.outcome!=="rejected").length ? adminData.support_archives.filter(archive=>archive.outcome!=="rejected").map(archive=><button type="button" key={archive.id} className={"support-ticket-card archived "+(supportArchiveSelection?.id===archive.id?"selected":"")} onClick={()=>{const member=adminData.profiles.find(person=>person.user_id===archive.user_id);if(member)openAdminMember(member,{tab:"support",ticketId:archive.ticket_id,focusId:archive.ticket_id});else{setSupportArchiveSelection(archive);setSupportTicketId(archive.ticket_id);loadSupportMessages(archive.ticket_id);}}}>
                        <div className="row-between"><b>{archive.resolution_code}</b><span className="support-status resolved">Đã lưu</span></div>
                        <strong>{archive.ticket_code} · {archive.subject}</strong>
                        <small>{archive.full_name || "Thành viên"} · {archive.phone || "Chưa có SĐT"}</small>
                        <p>{archive.resolution_summary}</p>
                        <small>{new Date(archive.confirmed_at).toLocaleString("vi-VN")}</small>
                      </button>) : <div className="empty">Chưa có hồ sơ xác nhận.</div>}
                    </div>}
                    {["rejected","all"].includes(adminStatusFilter) && <div className="support-archive-list">
                      <div className="eyebrow">LỊCH SỬ TỪ CHỐI</div>
                      {adminData.support_archives.filter(archive=>archive.outcome==="rejected").length ? adminData.support_archives.filter(archive=>archive.outcome==="rejected").map(archive=><button type="button" key={archive.id} className={"support-ticket-card archived "+(supportArchiveSelection?.id===archive.id?"selected":"")} onClick={()=>{setSupportArchiveSelection(archive);setSupportTicketId(archive.ticket_id);loadSupportMessages(archive.ticket_id);}}>
                        <div className="row-between"><b>{archive.resolution_code}</b><span className="support-status closed">Đã từ chối</span></div>
                        <strong>{archive.ticket_code} · {archive.subject}</strong>
                        <small>{archive.full_name || "Thành viên"} · {archive.phone || "Chưa có SĐT"}</small>
                        <p>{archive.rejection_reason || archive.resolution_summary}</p>
                        <small>{new Date(archive.confirmed_at).toLocaleString("vi-VN")}</small>
                      </button>) : <div className="empty">Chưa có phiếu bị từ chối.</div>}
                    </div>}
                  </div>
                  <div className="support-chat-panel">
                    {supportTicketId ? (() => {
                      const ticket = adminData.support_tickets.find(t=>t.id===supportTicketId);
                      const archive = supportArchiveSelection || (ticket?.status==="resolved" ? adminData.support_archives.find(row=>row.ticket_id===supportTicketId) : null);
                      const resolutionDueAt = ticket?.status==="answered" && ticket?.updated_at
                        ? new Date(new Date(ticket.updated_at).getTime() + 24 * 60 * 60 * 1000)
                        : null;

                      return <>
                        <div className="row-between"><div><div className="eyebrow">{archive?(archive.outcome==="rejected"?"HỒ SƠ TỪ CHỐI":archive.outcome==="auto_confirmed"?"HỒ SƠ TỰ ĐỘNG XÁC NHẬN SAU 24 GIỜ":"HỒ SƠ ĐÃ XÁC NHẬN"):"KIỂM TRA PHẢN ÁNH"}</div><h3>{archive?.ticket_code || ticket?.ticket_code || "Phiếu CSKH"}</h3><p>{archive?.subject || ticket?.subject || ""}</p><small>{archive?.full_name || ticket?.full_name || "Thành viên"} · {archive?.phone || ticket?.phone || "Chưa có SĐT"}</small></div></div>

                        <div className="support-messages">{supportMessages.map(message=><div key={message.id} className={"support-message "+(message.sender_role==="admin"?"mine":"theirs")}><small>{message.sender_role==="admin"?"Quản trị viên":"Thành viên"} · {new Date(message.created_at).toLocaleString("vi-VN")}</small><p>{message.body}</p>{message.attachment_url && <a className="support-attachment-link" href={message.attachment_url} target="_blank" rel="noreferrer"><img src={message.attachment_url} alt={message.attachment_name || "Ảnh minh họa phản ánh"}/><span><ImageIcon size={14}/> {message.attachment_name || "Mở ảnh đính kèm"}</span></a>}{message.attachment_path && !message.attachment_url && <small>Không tải được ảnh đính kèm.</small>}</div>)}{!supportMessages.length&&<div className="empty">Chưa có tin nhắn.</div>}</div>
                        {archive ? <div className="support-resolved-archive"><div className="eyebrow">{archive.outcome==="rejected"?"HỒ SƠ TỪ CHỐI":archive.outcome==="auto_confirmed"?"HỒ SƠ TỰ ĐỘNG XÁC NHẬN SAU 24 GIỜ":"HỒ SƠ ĐÃ XÁC NHẬN"}</div><b>{archive.resolution_code}</b><p>{archive.outcome==="rejected"?(archive.rejection_reason||archive.resolution_summary):archive.resolution_summary}</p><small>{archive.outcome==="rejected"?"Từ chối lúc: ":archive.outcome==="auto_confirmed"?"Tự động xác nhận lúc: ":"Xác nhận lúc: "}{new Date(archive.confirmed_at).toLocaleString("vi-VN")}</small></div>
                          : ticket?.status==="resolved" ? <div className="support-resolved-archive"><div className="eyebrow">{ticket.resolution_code?.startsWith("CG-XULY-AUTO-")?"HỒ SƠ TỰ ĐỘNG XÁC NHẬN SAU 24 GIỜ":"HỒ SƠ ĐÃ XÁC NHẬN"}</div><b>{ticket.resolution_code}</b><p>{ticket.resolution_summary}</p><small>{ticket.resolved_at?new Date(ticket.resolved_at).toLocaleString("vi-VN"):""}</small></div>
                          : ticket?.status==="answered"&&ticket?.resolution_summary ? <div className="support-confirm-box"><div className="eyebrow">ĐANG CHỜ THÀNH VIÊN XÁC NHẬN</div><p>{ticket.resolution_summary}</p><small>Thành viên có thể xác nhận ngay. Hạn tự động xác nhận: {resolutionDueAt?.toLocaleString("vi-VN") || "sau 24 giờ"}. Nếu không phản hồi trước thời hạn, CHỢGAME sẽ tự động xác nhận và lưu hồ sơ.</small></div>
                          : ticket?.status==="rejected" ? <div className="support-resolved-archive"><div className="eyebrow">HỒ SƠ TỪ CHỐI</div><b>{ticket.resolution_code}</b><p>{ticket.rejection_reason || ticket.resolution_summary}</p><small>{ticket.resolved_at?new Date(ticket.resolved_at).toLocaleString("vi-VN"):""}</small></div>
                          : ticket?.status==="closed" ? <div className="callout">Phiếu đã đóng.</div>
                          : <>
                            {supportReplyComposer("Viết phản hồi trực tiếp cho thành viên...", "Gửi phản hồi")}
                            <div className="support-resolve-box"><label>Kết quả xử lý gửi thành viên xác nhận<textarea rows="3" maxLength="4000" value={supportResolutionSummary} onChange={e=>setSupportResolutionSummary(e.target.value)} placeholder="Ghi rõ đã kiểm tra gì, hướng xử lý và kết quả..."/></label><div className="admin-actions"><button type="button" className="primary" disabled={supportLoading||supportResolutionSummary.trim().length<5} onClick={()=>adminResolveSupportTicket(ticket)}><Send size={16}/> Gửi kết quả · Chờ xác nhận</button><button type="button" disabled={supportLoading} onClick={()=>adminRejectSupportTicket(ticket)}><X size={16}/> Từ chối · Nhập lý do</button></div><small>Hồ sơ xác nhận và hồ sơ từ chối được lưu riêng bằng mã tra cứu riêng.</small></div>
                          </>}
                      </>;
                    })() : <div className="empty"><Headphones size={30}/><h3>Chọn một phản ánh</h3><p>Xem nội dung, ảnh đính kèm, trả lời và chờ thành viên xác nhận kết quả xử lý.</p></div>}
                  </div>
                </div>
              ): adminSection==="withdrawals" ? adminErrors.withdrawal_requests ? <div className="empty">Không tải được yêu cầu rút: {adminErrors.withdrawal_requests}</div> : <>
                {renderAdminStatusTabs("withdrawals",adminData.withdrawal_requests)}
                {filterAdminRows("withdrawals",adminData.withdrawal_requests).length ? <div className="admin-list">{filterAdminRows("withdrawals",adminData.withdrawal_requests).map(row=><article className="order" key={row.id}><div><b>{row.request_code||row.id} · {money(row.amount)} · {row.status==="pending"?"CHỜ DUYỆT":row.status==="approved"?"ĐÃ DUYỆT · CHỜ CHUYỂN":row.status==="paid"?"ĐÃ CHUYỂN TIỀN":"ĐÃ TỪ CHỐI"}</b><p>{row.full_name||"Chưa cập nhật"} · {row.phone||"Chưa có SĐT"}</p><small>Ngân hàng: {row.bank_name} · STK: {row.bank_account}</small><small style={{display:"block"}}>Chủ tài khoản: {row.bank_holder} · Zalo: {row.zalo_phone||"Chưa có"}</small><small style={{display:"block"}}>Gửi lúc: {row.created_at?new Date(row.created_at).toLocaleString("vi-VN"):""} · Duyệt lúc: {row.approved_at?new Date(row.approved_at).toLocaleString("vi-VN"):"Chưa duyệt"}</small>{row.provider_reference&&<small style={{display:"block"}}>Mã giao dịch chuyển: {row.provider_reference}</small>}{row.admin_note&&<small style={{display:"block"}}>Lý do từ chối: {row.admin_note}</small>}{row.proof_url&&<a className="admin-proof-preview" href={row.proof_url} target="_blank" rel="noreferrer"><img src={row.proof_url} alt="Ảnh chứng từ giao dịch rút tiền"/>Xem ảnh chứng từ sàn đã chuyển</a>}</div>{row.status==="pending"&&<div className="admin-actions"><button className="primary" onClick={()=>adminApproveWithdrawal(row)}>Duyệt yêu cầu</button><button onClick={()=>adminRejectWithdrawal(row)}>Từ chối · Hoàn tiền về ví</button></div>}{row.status==="approved"&&<div className="admin-actions withdrawal-proof-actions">
                  <label className="admin-payout-upload">
                    <span><ImageIcon size={16}/> {withdrawalProofFiles[row.id]?.name||"Tải ảnh giao dịch chuyển tiền của CHỢGAME"}</span>
                    <input type="file" accept="image/jpeg,image/png,image/webp" disabled={escrowActionBusy}
                      onChange={event=>{
                        const file=event.target.files?.[0]||null;if(!file)return;
                        if(!["image/jpeg","image/png","image/webp"].includes(file.type)||file.size>5*1024*1024){
                          setNotice("Ảnh chứng từ phải là JPG, PNG hoặc WEBP và không quá 5 MB.");event.target.value="";return;
                        }
                        setWithdrawalProofFiles(current=>({...current,[row.id]:file}));
                      }}/>
                  </label>
                  <button className="primary" disabled={!withdrawalProofFiles[row.id]||escrowActionBusy} onClick={()=>adminCompleteWithdrawal(row)}>{escrowActionBusy?"Đang lưu chứng từ...":"Xác nhận đã chuyển tiền"}</button>
                  <button onClick={()=>adminRejectWithdrawal(row)}>Từ chối · Hoàn tiền về ví</button>
                </div>}<button type="button" className="admin-member-history-link" onClick={()=>{const member=adminData.profiles.find(person=>person.user_id===row.user_id);if(member)openAdminMember(member,{tab:"finance",focusId:row.id});else setNotice("Không tìm thấy hồ sơ thành viên.");}}>Mở hồ sơ & lịch sử</button></article>)}</div> : <div className="empty">Không có yêu cầu rút trong mục này.</div>}
              </>
              : adminSection==="wallets" ? adminErrors.wallet_accounts ? <div className="empty">Không tải được số dư ví: {adminErrors.wallet_accounts}</div> : adminData.wallet_accounts.length ? <div className="admin-list">{adminData.wallet_accounts.map(row=><article className="order" key={row.user_id}><div><b>{row.user_id}</b><p>Khả dụng: {money(row.available_balance)} · Đang giữ: {money(row.held_balance)} · Chờ rút: {money(row.withdrawal_pending_balance)}</p></div></article>)}</div> : <div className="empty">Chưa có tài khoản ví phát sinh số dư.</div>
              : adminSection==="payment_settings" ? <div className="wallet-panel admin-bank-settings"><div className="eyebrow">CẤU HÌNH NHẬN TIỀN CHỢGAME</div><h3>Tài khoản nhận QR động</h3><p>Thông tin tài khoản nhận tiền được lấy từ QR mày gửi. Mỗi phiếu nạp sẽ có số tiền và mã chuyển khoản riêng.</p><label>Mã ngân hàng VietQR<input value={depositBankCode} onChange={e=>setDepositBankCode(e.target.value)} placeholder="Ví dụ: MBBank"/></label><label>Số tài khoản nhận<input value={depositBankAccount} onChange={e=>setDepositBankAccount(e.target.value)} placeholder="Số tài khoản"/></label><label>Tên chủ tài khoản<input value={depositAccountName} onChange={e=>setDepositAccountName(e.target.value)} placeholder="Tên chủ tài khoản"/></label><button className="primary" onClick={adminSaveDepositBank}>Lưu thông tin nhận tiền</button><div className="admin-payout-bank-settings"><div className="eyebrow">TÀI KHOẢN NHẬN DOANH THU SÀN</div><p>Đây là tài khoản chủ sàn dùng để nhận phần doanh thu đã đủ điều kiện rút, không dùng để thay thế số dư của người bán.</p><label>Mã ngân hàng<input value={payoutBankCode} onChange={event=>setPayoutBankCode(event.target.value)} placeholder="Ví dụ: MBBank"/></label><label>Số tài khoản<input value={payoutBankAccount} onChange={event=>setPayoutBankAccount(event.target.value)} placeholder="Số tài khoản chủ sàn"/></label><label>Tên chủ tài khoản<input value={payoutAccountName} onChange={event=>setPayoutAccountName(event.target.value)} placeholder="Tên chủ tài khoản"/></label><button type="button" className="primary" onClick={adminSavePayoutBank}>Lưu tài khoản nhận doanh thu</button></div><div className="callout"><Info size={18}/> Webhook SePay: https://ifjicfjtvcebvdhgmuku.supabase.co/functions/v1/chogame-sepay-webhook</div><p className="muted">Nạp tự động: {adminData.platform_settings[0]?.deposits_enabled?"Đang bật":"Đang khóa"} · Provider: {adminData.platform_settings[0]?.deposit_provider||"chưa cấu hình"}.</p><p className="muted">Còn phải liên kết tài khoản này với SePay, tạo webhook sự kiện tiền vào bằng xác thực API Key và đặt bí mật SEPAY_WEBHOOK_API_KEY trong Supabase Edge Function Secrets. Chưa bật nạp thật đến khi webhook được kiểm thử.</p></div>
              : adminSection==="fees" ? <div className="wallet-panel"><div className="eyebrow">CẤU HÌNH PHÍ SÀN</div><h3>Phí nền tảng cho đơn mới</h3><label>Tỷ lệ hoa hồng (%)<input type="number" min="0" max="100" step="0.01" value={feePercent} onChange={e=>setFeePercent(e.target.value)}/></label><p>Phí được khóa tại thời điểm người mua thanh toán. Đổi tỷ lệ không làm thay đổi đơn cũ.</p><button className="primary" onClick={adminSaveCommission}>Lưu tỷ lệ phí</button><p className="muted">Thanh toán mua hàng bằng ví: {adminData.platform_settings[0]?.wallet_enabled?"Đã bật":"Đang khóa"} · Nạp tự động: {adminData.platform_settings[0]?.deposits_enabled?"Đã bật":"Đang khóa"} · Rút tự động qua đối tác: {adminData.platform_settings[0]?.withdrawals_enabled?"Đã bật":"Đang khóa"}. Yêu cầu nạp/rút thủ công vẫn được Admin đối soát và xử lý theo quy trình riêng.</p><p className="muted">Không tự bật các công tắc thanh toán tự động nếu chưa kết nối và kiểm thử đối tác.</p></div>
              : adminSection==="transactions" ? adminErrors.transactions ? <div className="empty">Không tải được giao dịch: {adminErrors.transactions}</div> : <>
                {renderAdminStatusTabs("transactions",adminData.transactions)}
                {filterAdminRows("transactions",adminData.transactions).length ? <div className="admin-list">{filterAdminRows("transactions",adminData.transactions).map(row=><article className="order" key={row.id}><div><b>{row.payment_method||"Giao dịch"} · {money(row.amount)}</b><p>Đơn: {row.order_id} · {row.status}</p><small>{row.admin_note||"Không có ghi chú"} · {new Date(row.created_at).toLocaleString("vi-VN")}</small></div></article>)}</div> : <div className="empty">Không có giao dịch trong mục này.</div>}
              </>
              : adminSection==="penalties" ? (
                <div className="wallet-panel">
                  <div className="eyebrow">THEO DÕI VÀ THU PHÍ VI PHẠM</div>
                  <h3>Khoản phạt thành viên</h3>
                  {adminData.account_penalties.length ? <div className="admin-list">{adminData.account_penalties.map(row=>{
                    const member=adminData.profiles.find(person=>person.user_id===row.user_id);
                    return <article className="order" key={row.id}>
                      <div><b>{member?.full_name || "Thành viên"} · {row.penalty_type==="order_violation"?"Vi phạm 5%":"Không hoàn tất 4%"}</b>
                        <p>Đơn: {row.order_id} · Cơ sở tính: {money(row.base_amount)}</p>
                        <small>Phí: {money(row.penalty_amount)} · Đã thu: {money(row.collected_amount)} · Còn thiếu: {money(row.outstanding_amount)}</small>
                        <small style={{display:"block"}}>Trạng thái: {row.status} · {new Date(row.created_at).toLocaleString("vi-VN")}</small>
                        <small style={{display:"block"}}>{row.reason}</small>
                      </div>
                    </article>;
                  })}</div> : <div className="empty">Chưa phát sinh khoản phí phạt nào.</div>}
                </div>
              ) : adminSection==="wallet_ledger" ? adminErrors.wallet_ledger ? <div className="empty">Không tải được sổ ví: {adminErrors.wallet_ledger}</div> : adminData.wallet_ledger.length ? <div className="admin-list">{adminData.wallet_ledger.map(row=><article className="order" key={row.id}><div><b>{row.entry_type} · {money(row.amount)}</b><p>{row.direction} · User: {row.user_id}</p><small>{row.description} · {new Date(row.created_at).toLocaleString("vi-VN")}</small></div></article>)}</div> : <div className="empty">Sổ ví chưa có phát sinh.</div>
              : null}
              <p className="muted">Danh sách yêu cầu rút tự làm mới mỗi 15 giây khi Admin đang mở. Chỉ đánh dấu đã chuyển sau khi ngân hàng/đối tác xác nhận giao dịch hoàn tất.</p>
            </>}
          </section>
        )}

        {currentTab === "account" && !isAdminRoute && (
          <section className="form-wrap">
            <div className="eyebrow">THÔNG TIN CÁ NHÂN</div>
            <h2>Tài khoản</h2>

            {user ? (
              <>
                <div className="account-section-tabs">
                  <button className={accountSection === "profile" ? "active" : ""} onClick={() => setAccountSection("profile")}>Hồ sơ</button>
                  <button className={accountSection === "listings" ? "active" : ""} onClick={() => { setAccountSection("listings"); loadMyProducts(); }}><Store size={16}/> Sản phẩm của tôi</button>
                  <button className={accountSection === "wallet" ? "active" : ""} onClick={() => { setAccountSection("wallet"); setWalletView("overview"); loadWallet(user); }}><Wallet size={16}/> Ví</button>
                  <button className={accountSection === "notifications" ? "active" : ""} onClick={() => { setAccountSection("notifications"); setNotificationFilter("all"); loadNotifications(); }}><Bell size={16}/> Thông báo{unreadMemberNotifications ? " · "+unreadMemberNotifications : ""}</button>
                  <button className={accountSection === "support" ? "active" : ""} onClick={() => { setAccountSection("support"); loadMySupportTickets(); }}><Headphones size={16}/> Chăm sóc KH</button>
                </div>
                {accountSection === "notifications" ? (
                  <div className="account-panel wallet-panel notification-page">
                    <div className="row-between"><div><div className="eyebrow">TRUNG TÂM THÔNG BÁO</div><h3>Thông báo của bạn</h3><small>{unreadMemberNotifications} thông báo chưa đọc</small></div><button type="button" onClick={markAllNotificationsRead}><CheckCheck size={15}/> Đánh dấu tất cả đã đọc</button></div>
                    <div className="notification-filter-tabs">
                      {notificationFilterOptions.map(option=><button type="button" key={option.value} className={notificationFilter===option.value?"active":""} onClick={()=>setNotificationFilter(option.value)}>{option.label}<b>{option.value==="all"?notifications.length:notifications.filter(item=>notificationCategory(item)===option.value).length}</b></button>)}
                    </div>
                    {visibleNotifications.length ? visibleNotifications.map(item=><button type="button" key={item.id} className={"notification-page-item "+(!item.read_at?"unread":"")} onClick={()=>handleNotificationOpen(item)}>
                      <span className="notification-page-icon"><Bell size={17}/></span><span><b>{item.title}</b><small>{item.body}</small><time>{new Date(item.created_at).toLocaleString("vi-VN")}</time></span><ChevronRight size={17}/>
                    </button>) : <div className="empty">Chưa có thông báo nào. Khi có cập nhật đơn hàng, nạp/rút hoặc phản ánh CSKH, thông báo sẽ hiển thị tại đây.</div>}
                  </div>
                ) : accountSection === "support" ? (
                  <div className="account-panel support-user-layout">
                    <div className="wallet-panel support-submit-panel">
                      <div className="eyebrow">CHĂM SÓC KHÁCH HÀNG · CHỢGAME</div>
                      <h3>Gửi phản ánh / Yêu cầu hỗ trợ</h3>
                      <p>Nhập rõ vấn đề bạn gặp. Có thể đính kèm ảnh chụp màn hình để Admin kiểm tra nhanh hơn. Mỗi phản ánh sẽ có một mã phiếu riêng.</p>
                      <form className="listing-form" onSubmit={createSupportTicket}>
                        <label>Tiêu đề<input maxLength="120" required minLength="4" value={supportSubject} onChange={e=>setSupportSubject(e.target.value)} placeholder="Ví dụ: Cần hỗ trợ đơn hàng CG-MDH..."/></label>
                        <label>Nội dung phản ánh<textarea rows="5" maxLength="4000" required value={supportNewMessage} onChange={e=>setSupportNewMessage(e.target.value)} placeholder="Mô tả chi tiết vấn đề, mã đơn hoặc giao dịch liên quan..."/></label>
                        <label className="support-file-label"><span><Paperclip size={16}/> Ảnh minh họa (không bắt buộc)</span><input key={supportAttachment?.name || "no-support-file"} type="file" accept="image/jpeg,image/png,image/webp" onChange={e=>setSupportAttachment(e.target.files?.[0] || null)}/></label>
                        {supportAttachment && <div className="support-file-selected"><ImageIcon size={16}/><span>{supportAttachment.name}</span><small>{(supportAttachment.size/1024/1024).toFixed(2)} MB</small><button type="button" onClick={()=>setSupportAttachment(null)}>Bỏ ảnh</button></div>}
                        <small className="muted">Chỉ nhận ảnh JPG, PNG hoặc WEBP · tối đa 5 MB. Ảnh chỉ người gửi và quản trị viên được xem.</small>
                        <div className="callout"><ShieldCheck size={17}/> Nội dung và ảnh được lưu để Admin kiểm tra, trả lời. Khi Admin gửi kết quả xử lý, bạn mở phiếu và bấm “Xác nhận đã xử lý” nếu vấn đề đã được giải quyết.</div>
                        <button className="primary" disabled={supportLoading||!supportSubject.trim()||!supportNewMessage.trim()}><Send size={16}/> {supportLoading?"Đang lưu phản ánh...":"Gửi và lưu nội dung phản ánh"}</button>
                      </form>

                      <div className="support-user-history">
                        <div className="row-between"><div><div className="eyebrow">THEO DÕI PHẢN ÁNH</div><h3>Phiếu CSKH của tôi</h3></div><button type="button" onClick={loadMySupportTickets}><RefreshCw size={15}/> Tải lại</button></div>
                        {supportLoading && !supportTickets.length ? <div className="empty">Đang tải phiếu hỗ trợ...</div> : supportTickets.length ? supportTickets.map(ticket=><button type="button" key={ticket.id} className={"support-user-ticket "+(supportTicketId===ticket.id&&supportConversationOpen?"selected":"")} onClick={()=>{setSupportArchiveSelection(null);setSupportTicketId(ticket.id);setSupportConversationOpen(true);loadSupportMessages(ticket.id);}}>
                          <span className="support-user-ticket-main"><b>{ticket.ticket_code}</b><strong>{ticket.subject}</strong><small>{new Date(ticket.last_message_at || ticket.created_at).toLocaleString("vi-VN")}</small>{ticket.resolution_code&&<small className="support-resolution-code">Mã hồ sơ: {ticket.resolution_code}</small>}</span>
                          <span className={"support-status "+ticket.status}>{ticket.status==="open"?"Đang xử lý":ticket.status==="answered"?(ticket.resolution_summary?"Chờ bạn xác nhận · 24h":"CSKH đã phản hồi"):ticket.status==="resolved"?"Đã xác nhận hoàn tất":ticket.status==="rejected"?"Bị từ chối":"Đã đóng"}</span>
                          <ChevronRight size={17}/>
                        </button>) : <div className="empty">Bạn chưa gửi phản ánh nào.</div>}
                      </div>

                      {supportConversationOpen && supportTicketId && supportTickets.some(ticket=>ticket.id===supportTicketId) && (() => {
                        const ticket = supportTickets.find(item=>item.id===supportTicketId);
                        return <div className="support-user-conversation">
                          <div className="row-between"><div><div className="eyebrow">NỘI DUNG TRAO ĐỔI</div><h3>{ticket.ticket_code}</h3><p>{ticket.subject}</p></div><button type="button" onClick={()=>setSupportConversationOpen(false)}>Ẩn hội thoại</button></div>
                          <div className="support-messages">
                            {supportMessages.map(message=><div key={message.id} className={"support-message "+(message.sender_role==="user"?"mine":"theirs")}><small>{message.sender_role==="user"?"Bạn":"Chăm sóc khách hàng"} · {new Date(message.created_at).toLocaleString("vi-VN")}</small><p>{message.body}</p>{message.attachment_url && <a className="support-attachment-link" href={message.attachment_url} target="_blank" rel="noreferrer"><img src={message.attachment_url} alt={message.attachment_name || "Ảnh đính kèm"}/><span><ImageIcon size={14}/> {message.attachment_name || "Mở ảnh đính kèm"}</span></a>}{message.attachment_path&&!message.attachment_url&&<small>Không tải được ảnh đính kèm.</small>}</div>)}
                            {!supportMessages.length&&<div className="empty">Chưa có tin nhắn trong phiếu này.</div>}
                          </div>
                          {ticket.status==="resolved" ? <div className="support-resolved-archive"><div className="eyebrow">{ticket.resolution_code?.startsWith("CG-XULY-AUTO-")?"HỒ SƠ TỰ ĐỘNG XÁC NHẬN SAU 24 GIỜ":"HỒ SƠ ĐÃ XÁC NHẬN HOÀN TẤT"}</div><b>{ticket.resolution_code}</b><p>{ticket.resolution_summary}</p><small>{ticket.resolved_at?new Date(ticket.resolved_at).toLocaleString("vi-VN"):""}</small><div className="callout">{ticket.resolution_code?.startsWith("CG-XULY-AUTO-")?"Hệ thống tự động xác nhận do bạn không phản hồi trong 24 giờ.":"Hồ sơ đã lưu. Hãy giữ mã này để tra cứu khi cần."}</div></div>
                            : ticket.status==="rejected" ? <div className="support-resolved-archive"><div className="eyebrow">LỊCH SỬ TỪ CHỐI</div><b>{ticket.resolution_code}</b><p>{ticket.rejection_reason || ticket.resolution_summary}</p><small>{ticket.resolved_at?new Date(ticket.resolved_at).toLocaleString("vi-VN"):""}</small><div className="callout">Phiếu đã được lưu vào lịch sử từ chối. Nếu cần hỗ trợ vấn đề khác, vui lòng tạo phiếu mới.</div></div>
                            : ticket.status==="closed" ? <div className="callout">Phiếu đã được đóng. Nếu cần hỗ trợ thêm, hãy gửi phản ánh mới.</div>
                            : <>
                              {ticket.status==="answered"&&ticket.resolution_summary&&<div className="support-confirm-box"><div className="eyebrow">KẾT QUẢ ADMIN GỬI</div><p>{ticket.resolution_summary}</p><button type="button" className="primary" disabled={supportLoading} onClick={()=>confirmSupportResolution(ticket)}><CheckCheck size={16}/> Xác nhận đã xử lý xong</button><small>Bạn có thể xác nhận ngay khi vấn đề đã được giải quyết. Nếu không phản hồi trong 24 giờ kể từ lúc Admin gửi kết quả, CHỢGAME sẽ tự động xác nhận và lưu hồ sơ. Nếu chưa đồng ý kết quả, hãy gửi phản hồi trước hạn.</small></div>}
                              {supportReplyComposer("Nhập phản hồi hoặc bổ sung thông tin cho quản trị viên...", "Gửi tin nhắn")}
                            </>}
                        </div>;
                      })()}
                    </div>
                  </div>
                ) : accountSection === "listings" ? (
                  <div className="account-panel">
                    <div className="row-between"><h3>Kho sản phẩm của tôi</h3><button onClick={loadMyProducts}><RefreshCw size={15}/> Tải lại</button></div>
                    {editingProduct && <form className="wallet-panel listing-form" onSubmit={e=>{e.preventDefault();saveProductEdit();}}>
                      <div className="row-between"><h3>Chỉnh sửa sản phẩm</h3><button type="button" onClick={()=>setEditingProduct(null)}>Đóng</button></div>
                      <label>Tên game<input required maxLength="100" value={editingProduct.game_name} onChange={e=>setEditingProduct({...editingProduct,game_name:e.target.value})}/></label>
                      <label>Mô tả<textarea required minLength="10" maxLength="5000" value={editingProduct.description} onChange={e=>setEditingProduct({...editingProduct,description:e.target.value})}/></label>
                      <label>Giá (VNĐ)<input required type="number" min={Number(editingProduct.original_price) < MIN_LISTING_PRICE ? editingProduct.original_price : MIN_LISTING_PRICE} step="1" value={editingProduct.price} onChange={e=>setEditingProduct({...editingProduct,price:e.target.value})}/><small className="muted">Giá mới tối thiểu: 50.000 VNĐ. Tin cũ dưới mức này có thể giữ nguyên giá hiện tại.</small></label>
                      <div className="listing-credentials-box">
                        <div className="eyebrow">THÔNG TIN ĐĂNG NHẬP GAME · RIÊNG TƯ</div>
                        <label>Tên đăng nhập game<input required maxLength="500" value={editingProduct.login_name || ""} onChange={e=>setEditingProduct({...editingProduct,login_name:e.target.value})}/></label>
                        <label>Mật khẩu game<input required type="password" maxLength="1000" value={editingProduct.login_password || ""} onChange={e=>setEditingProduct({...editingProduct,login_password:e.target.value})}/></label>
                        <label>Ghi chú bàn giao<textarea rows="2" maxLength="2000" value={editingProduct.delivery_note || ""} onChange={e=>setEditingProduct({...editingProduct,delivery_note:e.target.value})}/></label>
                        <small>Thông tin này không công khai. Người mua chỉ xem được sau khi đã thanh toán đơn.</small>
                      </div>
                      <p className="muted">Khi sửa, tin sẽ chuyển về chờ duyệt để quản trị viên kiểm tra lại.</p>
                      <button className="primary" disabled={busy}>{busy?"Đang lưu...":"Lưu thay đổi"}</button>
                    </form>}
                    <div className="seller-inventory-summary">
                      <div><b>{myProducts.filter(item=>item.status==="approved").length}</b><span>Đang bán</span></div>
                      <div><b>{myProducts.filter(item=>item.status==="pending").length}</b><span>Chờ duyệt</span></div>
                      <div><b>{myProducts.filter(item=>item.status==="sold").length}</b><span>Đang giao dịch</span></div>
                      <div><b>{myProducts.filter(item=>item.status==="completed").length}</b><span>Đã hoàn tất</span></div>
                    </div>
                    <div className="seller-inventory-toolbar">
                      <div className="seller-inventory-filters">
                        <div className="my-product-type-tabs">
                          <button type="button" className={myProductTypeFilter==="all"?"active":""} onClick={()=>setMyProductTypeFilter("all")}>Tất cả loại</button>
                          <button type="button" className={myProductTypeFilter==="fixed"?"active":""} onClick={()=>setMyProductTypeFilter("fixed")}>Giá cố định</button>
                          <button type="button" className={myProductTypeFilter==="auction"?"active":""} onClick={()=>setMyProductTypeFilter("auction")}>Đấu giá</button>
                        </div>
                        <div className="my-product-status-tabs">
                        <button type="button" className={myProductsFilter==="approved"?"active":""} onClick={()=>setMyProductsFilter("approved")}>Đang bán <b>{myProducts.filter(item=>item.status==="approved").length}</b></button>
                        <button type="button" className={myProductsFilter==="pending"?"active":""} onClick={()=>setMyProductsFilter("pending")}>Chờ duyệt <b>{myProducts.filter(item=>item.status==="pending").length}</b></button>
                        <button type="button" className={myProductsFilter==="sold"?"active":""} onClick={()=>setMyProductsFilter("sold")}>Đang giao dịch <b>{myProducts.filter(item=>item.status==="sold").length}</b></button>
                        <button type="button" className={myProductsFilter==="completed"?"active":""} onClick={()=>setMyProductsFilter("completed")}>Đã hoàn tất <b>{myProducts.filter(item=>item.status==="completed").length}</b></button>
                        <button type="button" className={myProductsFilter==="removed"?"active":""} onClick={()=>setMyProductsFilter("removed")}>Đã gỡ / từ chối <b>{myProducts.filter(item=>["removed","hidden","rejected"].includes(item.status)).length}</b></button>
                        </div>
                      </div>
                      <button type="button" className="primary seller-new-listing" onClick={()=>setTab("sell")}><PlusCircle size={16}/> Đăng bán mới</button>
                    </div>
                    {myProductsLoading ? <div className="empty">Đang tải sản phẩm...</div> : (() => {
                      const visibleItems = myProducts.filter(item =>
                        (myProductsFilter === "removed"
                          ? ["removed","hidden","rejected"].includes(item.status)
                          : item.status === myProductsFilter)
                        && (myProductTypeFilter === "all" || item.listing_type === myProductTypeFilter)
                      );
                      return visibleItems.length ? <div className="seller-product-grid">
                        {visibleItems.map(item => {
                          const cover = Array.isArray(item.image_urls) && item.image_urls[0] ? productImageUrl(item.image_urls[0]) : "";
                          const stateLabel = item.status==="approved"?"ĐANG BÁN":item.status==="pending"?"CHỜ DUYỆT":item.status==="sold"?"ĐANG GIAO DỊCH":item.status==="completed"?"ĐÃ HOÀN TẤT":item.status==="rejected"?"BỊ TỪ CHỐI":"ĐÃ GỠ";
                          const linkedOrder = orders.find(order => order.product_id === item.id);
                          return <article className="seller-product-card" key={item.id}>
                            <div className="seller-product-cover">
                              {cover ? <img src={cover} alt={item.game_name}/> : <div className="seller-product-no-cover"><ImageIcon size={24}/><span>Chưa có ảnh</span></div>}
                              <span className={"seller-product-state state-"+item.status}>{stateLabel}</span>
                            </div>
                            <div className="seller-product-content">
                              <small className="seller-product-code">{item.product_code || item.id}</small>
                              <h4>{item.game_name}</h4>
                              <strong className="seller-product-price">{item.listing_type==="auction" ? "Đấu giá · "+money(item.price) : money(item.price)}</strong>
                              {item.listing_type==="auction" && <div className="seller-auction-summary">
                                <b>PHIÊN ĐẤU GIÁ</b>
                                <span>Bước giá: {money(item.auction_min_increment)}</span>
                                <span>Đếm ngược mỗi lượt: {item.auction_countdown_minutes} phút</span>
                                <span>{item.auction?.bid_count ? item.auction.bid_count+" lượt · Giá cao nhất "+money(item.auction.current_price) : "Chưa có người đặt giá"}</span>
                                {item.auction?.auction_status==="active" && item.auction.ends_at && <span>Còn {formatAuctionCountdown(new Date(item.auction.ends_at).getTime()-auctionClockNow)}</span>}
                              </div>}
                              <p>{item.description || "Chưa có mô tả sản phẩm."}</p>
                              <div className="seller-product-meta">
                                <span>{Array.isArray(item.image_urls)?item.image_urls.length:0} ảnh</span>
                                <span>{item.created_at?new Date(item.created_at).toLocaleDateString("vi-VN"):""}</span>
                              </div>
                              {item.rejection_reason && <div className="seller-product-reason">Lý do: {item.rejection_reason}</div>}
                              {item.deletion_reason && <div className="seller-product-reason">Lý do gỡ: {item.deletion_reason}</div>}
                              <div className="seller-product-actions">
                                {linkedOrder && ["sold","completed"].includes(item.status) && <button type="button" onClick={()=>{setTab("orders");loadOrderChat(linkedOrder.id,false,linkedOrder.moderation_warning||"");}}><MessageCircle size={14}/> Chat đơn</button>}
                                {![ "sold","completed" ].includes(item.status) && <>
                                  <button type="button" onClick={()=>openEditProduct(item)}><Pencil size={14}/> Sửa tin</button>
                                  {item.status!=="removed" && item.status!=="hidden" && <button type="button" className="seller-delete-action" onClick={()=>deleteMyProduct(item)}><Trash2 size={14}/> Gỡ tin</button>}
                                </>}
                              </div>
                            </div>
                          </article>;
                        })}
                      </div> : <div className="empty seller-inventory-empty">
                        {myProductsFilter==="approved"?"Chưa có tin nào đang bán trên sàn.":myProductsFilter==="pending"?"Không có tin nào chờ duyệt.":myProductsFilter==="sold"?"Chưa có đơn nào đang giao dịch.":myProductsFilter==="completed"?"Chưa có giao dịch nào hoàn tất.":"Không có tin nào đã gỡ hoặc bị từ chối."}
                      </div>;
                    })()}
                  </div>
                ) : accountSection === "wallet" ? (
                  <div className="account-panel">
                    {accountPenalties.some(item=>Number(item.outstanding_amount||0)>0) && <div className="wallet-panel penalty-panel">
                       <div className="eyebrow">KHOẢN PHÍ CHƯA THANH TOÁN</div>
                       <h3>{money(accountPenalties.reduce((sum,item)=>sum+Number(item.outstanding_amount||0),0))}</h3>
                       <p>Khoản phí đã được ghi nhận theo đơn. Tài khoản sẽ tạm khóa đăng bán, mua hàng và rút tiền cho đến khi thanh toán hết số còn thiếu.</p>
                       {accountPenalties.filter(item=>Number(item.outstanding_amount||0)>0).map(item=><article className="order" key={item.id}>
                         <div><b>{item.penalty_type==="order_violation"?"Phí vi phạm 5%":"Phí giao dịch không hoàn tất 4%"}</b>
                           <p>Đơn: {item.order_id}</p><small>Đã thu: {money(item.collected_amount)} · Còn thiếu: {money(item.outstanding_amount)}</small>
                           <small style={{display:"block"}}>{item.reason}</small>
                         </div>
                       </article>)}
                       <button type="button" className="primary" disabled={walletBusy||Number(wallet.available_balance||0)<=0} onClick={payAccountPenalties}>
                         {walletBusy?"Đang thanh toán...":"Thanh toán phí từ số dư ví"}
                       </button>
                     </div>}
                     <div className="wallet-subnav" role="tablist" aria-label="Các mục ví">
                      {[
                        ["overview","Tổng quan"],["deposit","Nạp tiền"],["withdrawal","Rút tiền"],["history","Lịch sử"]
                      ].map(([value,label]) => <button type="button" key={value} className={walletView===value?"active":""} onClick={()=>setWalletView(value)}>{label}</button>)}
                    </div>
                    {walletView === "overview" && <div className="wallet-overview-note"><b>Ví CHỢGAME</b><span>Xem số dư khả dụng, tiền đang giữ cho đơn hàng và khoản chờ rút. Chọn Nạp tiền hoặc Rút tiền để thao tác riêng từng mục.</span></div>}
                    {walletView === "overview" && (
                    <div className="product-grid wallet-summary">
                      <article className="product"><div className="product-body"><div className="eyebrow">SỐ DƯ KHẢ DỤNG</div><h2>{money(wallet.available_balance)}</h2></div></article>
                      <article className="product"><div className="product-body"><div className="eyebrow">ĐANG GIỮ CHO ĐƠN</div><h2>{money(wallet.held_balance)}</h2></div></article>
                      <article className="product"><div className="product-body"><div className="eyebrow">CHỜ RÚT</div><h2>{money(wallet.withdrawal_pending_balance)}</h2></div></article>
                    </div>

                    )}
                    {walletView === "deposit" && (
                    <div className="wallet-panel">
                      <div className="eyebrow">NẠP TIỀN · QR RIÊNG TỪNG GIAO DỊCH</div>
                      {depositTicket && ["pending", "reported"].includes(depositTicket.status) ? (
                        <div className="deposit-active">
                          <div>
                            <b>Đang có phiếu nạp chờ xử lý</b>
                            <p>{depositTicket.request_code || depositTicket.transfer_content} · {money(depositTicket.amount)}</p>
                            <small>{depositTicket.status === "reported" ? "Đã báo chuyển khoản · Chờ Admin kiểm tra" : depositTicket.provider === "sepay" ? "Đã tạo QR · Chờ SePay xác nhận tiền vào tự động" : "Chưa báo chuyển khoản"}</small>
                          </div>
                          <button type="button" className="primary" onClick={()=>setDepositModalOpen(true)}>Mở phiếu nạp / Xem QR</button>
                        </div>
                      ) : (
                        <>
                          <p>Nhập số tiền muốn nạp. Hệ thống tạo phiếu riêng kèm QR, mã chuyển khoản và thông tin người nạp.</p>
                          <form className="listing-form" onSubmit={requestWalletDeposit}>
                            <label>Số tiền muốn nạp (VNĐ)<input type="number" min="1" step="1" required value={depositAmount} onChange={e=>setDepositAmount(e.target.value)} placeholder="Ví dụ: 200000"/></label>
                            <div className="callout"><ShieldCheck size={17}/> Chuyển đúng số tiền và mã nội dung trên QR. Khi tiền vào tài khoản, SePay tự đối chiếu và cộng vào ví. Không cần tải biên lai hoặc nhắn Admin.</div>
                            <button className="primary" disabled={walletBusy || !supabase}>{walletBusy?"Đang tạo phiếu...":"Tạo phiếu nạp / Hiện QR"}</button>
                          </form>
                        </>
                      )}
                      
                    </div>
                    )}
                    {walletView === "withdrawal" && (
                    <div className="wallet-panel">
                      <div className="eyebrow">RÚT TIỀN VỀ NGÂN HÀNG</div>
                      <p>Nhập số tiền muốn rút. Yêu cầu sẽ được gửi cho Admin duyệt; số tiền sẽ tạm giữ, không thể dùng để mua hàng trong lúc chờ.</p>
                      <p className="muted">Tài khoản nhận: {profile.bank_name || "Chưa cập nhật ngân hàng"} · {profile.bank_account || "Chưa có số tài khoản"} · {profile.bank_holder || "Chưa có tên chủ tài khoản"}. Vào mục Hồ sơ để cập nhật trước khi gửi yêu cầu.</p>
                      <form className="listing-form" onSubmit={requestWalletWithdrawal}>
                        <label>Số tiền muốn rút (VNĐ)<input type="number" min="1" step="1" required value={withdrawalAmount} onChange={e=>setWithdrawalAmount(e.target.value)} placeholder="Nhập số tiền"/></label>
                        <div className="callout"><ShieldCheck size={17}/> Quy trình: Bạn gửi yêu cầu → Admin duyệt hoặc từ chối. Nếu được duyệt, Admin sẽ chuyển khoản vào tài khoản đã đăng ký. Trạng thái chỉ hoàn tất sau khi Admin xác nhận đã chuyển tiền.</div>
                        <button className="primary" disabled={walletBusy}>{walletBusy?"Đang gửi yêu cầu...":"Tạo yêu cầu rút tiền"}</button>
                      </form>
                    </div>
                    )}
                    {walletView === "history" && (
                      <>
                    <div className="wallet-panel">
                      <div className="eyebrow">LỊCH SỬ VÍ</div>
                      {walletLedger.length ? walletLedger.map(entry=><article className="order" key={entry.id}><div><b>{entry.description || entry.entry_type}</b><p>{entry.direction} · {money(entry.amount)} · {new Date(entry.created_at).toLocaleString("vi-VN")}</p></div></article>) : <div className="empty">Chưa có biến động ví.</div>}
                    </div>
                    <div className="wallet-panel">
                      <div className="eyebrow">YÊU CẦU NẠP / RÚT</div>
                      {[...depositRequests.map(x=>({...x,kind:"Nạp"})),...withdrawalRequests.map(x=>({...x,kind:"Rút"}))].sort((a,b)=>new Date(b.created_at)-new Date(a.created_at)).map(item=><article className="order" key={item.kind+item.id}><div><b>{item.kind} · {item.request_code||item.transfer_content||item.id} · {money(item.amount)}</b><p>{item.kind==="Rút" ? ({"pending":"Chờ Admin duyệt","approved":"Đã duyệt · Chờ chuyển khoản","paid":"Đã chuyển tiền","rejected":"Bị từ chối"}[item.status] || item.status) : (item.provider==="sepay" && item.status==="pending" ? "Chờ SePay tự động xác nhận" : ({"pending":"Chờ chuyển khoản","reported":"Đã báo chuyển · Chờ Admin kiểm tra","confirmed":"Đã cộng vào ví","rejected":"Bị từ chối","expired":"Đã đóng phiếu"}[item.status] || item.status))} · {new Date(item.created_at).toLocaleString("vi-VN")}</p>{item.transfer_content&&<small>Nội dung chuyển khoản: {item.transfer_content}</small>}{item.status==="rejected"&&item.admin_note&&<small style={{display:"block"}}>Lý do từ chối: {item.admin_note}</small>}{item.bank_name&&<small style={{display:"block"}}>Ngân hàng rút: {item.bank_name} · {item.bank_account} · {item.bank_holder}</small>}</div></article>)}
                      {!depositRequests.length&&!withdrawalRequests.length&&<div className="empty">Chưa có yêu cầu nào.</div>}
                    </div>
                      </>
                    )}
                    <p className="muted">Nạp SePay được xác nhận tự động sau khi đối chiếu giao dịch tiền vào. Rút tiền thành viên hiện vẫn cần Admin duyệt và chuyển khoản thật; API chi hộ tự động chưa được kết nối. Ảnh biên lai không thay thế xác nhận giao dịch ngân hàng.</p>
                    <button onClick={()=>loadWallet(user)}><RefreshCw size={15}/> Làm mới ví</button>
                  </div>
                ) : (
                <>
                <div className="profile">
                  <div className="avatar">
                    {(profile.full_name || user.user_metadata?.full_name || "U").trim().charAt(0).toUpperCase()}
                  </div>

                  <div>
                    <b>
                      {user.user_metadata?.full_name ||
                        "Thành viên CHỢGAME"}
                    </b>
                    <small>Tài khoản Google đã đăng nhập. Thông tin đăng nhập được giữ riêng tư; mã thành viên, ví và lịch sử giao dịch chỉ thuộc tài khoản này.</small>
                    <button type="button" className="switch-google-account account-switch-google" disabled={busy} onClick={signInWithGoogle}>
                      <RefreshCw size={15}/> Đổi tài khoản Google
                    </button>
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

      {supportConversationOpen && supportTicketId && !isAdminRoute && (
        <div className="modal-back support-conversation-back">
          <section className="modal support-conversation-modal" role="dialog" aria-modal="true" aria-labelledby="support-conversation-title">
            <button type="button" className="modal-x" onClick={()=>setSupportConversationOpen(false)} aria-label="Đóng hội thoại"><X/></button>
            <div className="eyebrow">HỘI THOẠI CHĂM SÓC KHÁCH HÀNG</div>
            <h2 id="support-conversation-title">{supportTickets.find(t=>t.id===supportTicketId)?.ticket_code || "Phiếu hỗ trợ"}</h2>
            <p>{supportTickets.find(t=>t.id===supportTicketId)?.subject || ""}</p>
            <div className="support-messages">
              {supportMessages.map(message=><div key={message.id} className={"support-message "+(message.sender_role==="user"?"mine":"theirs")}>
                <small>{message.sender_role==="user"?"Bạn":"Chăm sóc khách hàng"} · {new Date(message.created_at).toLocaleString("vi-VN")}</small>
                <p>{message.body}</p>
                {message.attachment_url && <a className="support-attachment-link" href={message.attachment_url} target="_blank" rel="noreferrer"><img src={message.attachment_url} alt={message.attachment_name || "Ảnh đính kèm"}/><span><ImageIcon size={14}/> {message.attachment_name || "Xem ảnh"}</span></a>}
              </div>)}
              {!supportMessages.length && <div className="empty">Chưa có nội dung trao đổi.</div>}
            </div>
            {supportTickets.find(t=>t.id===supportTicketId)?.status==="answered" && supportTickets.find(t=>t.id===supportTicketId)?.resolution_summary ? (
              <div className="support-confirm-box">
                <div className="eyebrow">KẾT QUẢ ADMIN ĐÃ GỬI · CHỜ BẠN XÁC NHẬN</div>
                <p>{supportTickets.find(t=>t.id===supportTicketId)?.resolution_summary}</p>
                <button type="button" className="primary" disabled={supportLoading} onClick={()=>confirmSupportResolution(supportTickets.find(t=>t.id===supportTicketId))}>
                  <CheckCheck size={16}/> Xác nhận đã xử lý xong
                </button>
                <small>Nút này chỉ xuất hiện sau khi Admin bấm “Gửi kết quả xử lý”. Bạn có 24 giờ để xác nhận hoặc gửi phản hồi; hết hạn hệ thống sẽ tự động xác nhận và lưu hồ sơ.</small>
              </div>
            ) : supportTickets.find(t=>t.id===supportTicketId)?.status==="resolved" ? (
              <div className="support-resolved-archive">
                <div className="eyebrow">KẾT QUẢ ĐÃ ĐƯỢC XÁC NHẬN</div>
                <b>{supportTickets.find(t=>t.id===supportTicketId)?.resolution_code}</b>
                <p>{supportTickets.find(t=>t.id===supportTicketId)?.resolution_summary}</p>
                <small>Hồ sơ đã lưu. Mã này có thể dùng để tra cứu lại với CSKH.</small>
              </div>
            ) : (
              supportReplyComposer("Nhập thêm thông tin hoặc trả lời CSKH...", "Gửi tin nhắn")
            )}
          </section>
        </div>
      )}

      {selectedPurchaseProduct && (
        <div className="modal-back admin-product-modal-back" role="presentation">
          <section className="modal admin-product-modal purchase-detail-modal" role="dialog" aria-modal="true" aria-labelledby="purchase-detail-title">
            <button type="button" className="modal-x" onClick={()=>{setSelectedPurchaseProduct(null);setPurchasePolicyAgreed(false);}} aria-label="Đóng chi tiết sản phẩm"><X/></button>
            <div className="eyebrow">{selectedPurchaseProduct.listing_type==="auction"?"THÔNG TIN PHIÊN ĐẤU GIÁ · CHỢGAME":"THÔNG TIN SẢN PHẨM · THANH TOÁN CHỢGAME"}</div>
            <h2 id="purchase-detail-title">{selectedPurchaseProduct.product_code || selectedPurchaseProduct.id}</h2>
            {(() => {
              const gallery = (Array.isArray(selectedPurchaseProduct.image_urls) ? selectedPurchaseProduct.image_urls : [])
                .map(productImageUrl).filter(Boolean);
              if (!gallery.length) {
                const cover = productImage(selectedPurchaseProduct);
                if (cover) gallery.push(productImageUrl(cover) || cover);
              }
              const activeIndex = Math.min(selectedPurchaseImageIndex, Math.max(0, gallery.length - 1));
              const sellerLabel = "Ẩn danh · Giao dịch qua CHỢGAME";
              return <>
                <div className="purchase-detail-main">
                  <div className="purchase-gallery">
                    {gallery.length ? (
                      <>
                        <div className="purchase-gallery-stage">
                          <img src={gallery[activeIndex]} alt={"Ảnh sản phẩm " + (activeIndex + 1)} />
                          <span className="purchase-gallery-counter">{activeIndex + 1} / {gallery.length}</span>
                          {gallery.length > 1 && <>
                            <button type="button" className="purchase-gallery-prev" aria-label="Ảnh trước" onClick={()=>setSelectedPurchaseImageIndex(index=>(index-1+gallery.length)%gallery.length)}>‹</button>
                            <button type="button" className="purchase-gallery-next" aria-label="Ảnh tiếp theo" onClick={()=>setSelectedPurchaseImageIndex(index=>(index+1)%gallery.length)}>›</button>
                          </>}
                        </div>
                        {gallery.length > 1 && <div className="purchase-gallery-thumbs">
                          {gallery.map((url,index)=><button type="button" key={url+"-"+index} className={index===activeIndex?"active":""} onClick={()=>setSelectedPurchaseImageIndex(index)} aria-label={"Xem ảnh "+(index+1)}>
                            <img src={url} alt={"Ảnh thu nhỏ "+(index+1)}/>
                          </button>)}
                        </div>}
                      </>
                    ) : <div className="purchase-gallery-empty">Người bán chưa tải ảnh sản phẩm.</div>}
                  </div>
                  <div className="purchase-detail-info">
                    <div className="product-code">{selectedPurchaseProduct.product_code || selectedPurchaseProduct.id}</div>
                    <h3>{selectedPurchaseProduct.game_name || "Tài khoản game"}</h3>
                    <div className="purchase-price">{selectedPurchaseProduct.listing_type==="auction"
                      ? money(selectedPurchaseProduct.auction?.current_price || selectedPurchaseProduct.auction?.starting_price || selectedPurchaseProduct.price)
                      : money(selectedPurchaseProduct.price)}</div>
                    <p className="purchase-description">{selectedPurchaseProduct.description || "Người bán chưa nhập mô tả chi tiết."}</p>
                    <div className="purchase-meta">
                      <div><small>MÃ SẢN PHẨM</small><b>{selectedPurchaseProduct.product_code || selectedPurchaseProduct.id}</b></div>
                      <div><small>TÌNH TRẠNG</small><b>Đã được CHỢGAME duyệt</b></div>
                      <div><small>NGÀY ĐĂNG</small><b>{selectedPurchaseProduct.created_at ? new Date(selectedPurchaseProduct.created_at).toLocaleString("vi-VN") : "Đang cập nhật"}</b></div>
                      <div><small>TRUNG GIAN</small><b>{sellerLabel}</b></div>
                      <div><small>ẢNH ĐÃ ĐĂNG</small><b>{gallery.length} ảnh</b></div>
                    </div>
                    <p className="purchase-privacy-note">Thông tin đăng nhập game được lưu riêng. Sau khi thanh toán, hai bên trao đổi qua Chat riêng của đơn; thông tin liên hệ cá nhân không hiển thị cho đối tác.</p>
                    {user ? <p className="purchase-balance">Số dư ví hiện tại: {money(wallet.available_balance)}</p> : <p className="muted">Đăng nhập để kiểm tra số dư và thanh toán.</p>}
                  </div>
                </div>
              </>;
            })()}
            <div className="purchase-policy-box">
              <div className="eyebrow">CHÍNH SÁCH GIAO DỊCH CHỢGAME · ĐỌC TRƯỚC KHI THANH TOÁN</div>
              <ul>
                {selectedPurchaseProduct.listing_type==="auction"
                  ? <li>Đặt giá sẽ tạm giữ số tiền đang dẫn đầu trong ví; nếu bị trả cao hơn, tiền được hoàn lại. Khi hết giờ, người dẫn đầu thắng. Sau bàn giao thành công, sàn khấu trừ phí 5% từ khoản người bán nhận.</li>
                  : <li>Tiền được trừ từ ví khả dụng và giữ trong hệ thống; chưa chuyển ngay cho người bán.</li>}
                <li>Thông tin số điện thoại, Zalo và Gmail của hai bên được ẩn. Trao đổi và bàn giao chỉ thực hiện trong Chat riêng của đơn hàng.</li>
                <li>Thời hạn xử lý là 24 giờ kể từ lúc thanh toán. Hết hạn, đơn được chuyển Admin xem hội thoại và xác định bên không thực hiện nghĩa vụ.</li>
                <li>Nếu hết 24 giờ mà chưa đủ xác nhận của hai bên, đơn được chuyển Admin kiểm tra. Admin chọn hoàn 100% cho người mua hoặc hoàn 95% và giữ 5% phí giao dịch không thành công; phải ghi rõ căn cứ xử lý.</li>
                <li>Không gửi số điện thoại, Zalo, Gmail, link mạng xã hội, mã QR hoặc yêu cầu giao dịch bên ngoài. Tin nhắn có dấu hiệu chia sẻ liên hệ sẽ bị tự động chặn và lưu để Admin kiểm tra.</li>
                <li>Nếu Admin xác định có gian lận/vi phạm: đơn có thể bị kết thúc, người mua được hoàn đủ tiền, sản phẩm bị gỡ và bên vi phạm chịu phí 5% giá trị đơn.</li>
                <li>Chỉ xác nhận đã nhận/bàn giao khi đã kiểm tra đúng tài khoản. Tiền chỉ quyết toán sau khi đủ xác nhận và Admin xử lý.</li>
              </ul>
              <label className="purchase-policy-accept">
                <input type="checkbox" checked={purchasePolicyAgreed} onChange={e=>setPurchasePolicyAgreed(e.target.checked)}/>
                <span>{selectedPurchaseProduct.listing_type==="auction"?"Tôi đã đọc và đồng ý quy tắc đấu giá, giữ tiền và bàn giao của CHỢGAME.":"Tôi đã đọc và đồng ý chính sách giao dịch, bàn giao và xác nhận của CHỢGAME."}</span>
              </label>
            </div>
            {selectedPurchaseProduct.listing_type === "auction" ? (
              !user ? (
                <button type="button" className="primary full" onClick={()=>{setSelectedPurchaseProduct(null);signIn();}}>Đăng nhập để đấu giá</button>
              ) : (
                <div className="auction-bid-panel">
                  {(() => {
                    const auction = selectedPurchaseProduct.auction || {};
                    const currentPrice = Number(auction.current_price || auction.starting_price || selectedPurchaseProduct.price || 0);
                    const minimumBid = auction.bid_count
                      ? currentPrice + Number(auction.min_increment || selectedPurchaseProduct.auction_min_increment || 0)
                      : Number(auction.starting_price || selectedPurchaseProduct.price || 0);
                    const bidAmount = Number(auctionBidAmount);
                    const timeLeft = auction.ends_at ? new Date(auction.ends_at).getTime()-auctionClockNow : null;
                    return <>
                      <div className="auction-bid-current">
                        <small>{auction.bid_count ? "GIÁ CAO NHẤT HIỆN TẠI" : "GIÁ KHỞI ĐIỂM"}</small>
                        <strong>{money(currentPrice)}</strong>
                        <span>{auction.bid_count || 0} lượt trả giá · Bước giá tối thiểu {money(auction.min_increment || selectedPurchaseProduct.auction_min_increment)}</span>
                      </div>
                      <div className="auction-fee-note">Phí sàn 5% được khấu trừ từ tiền người bán nhận khi đơn hoàn tất. Người thắng thanh toán đúng mức giá trúng.</div>
                      <div className="auction-bid-timer">
                        {auction.auction_status === "waiting_first_bid"
                          ? "ĐỒNG HỒ CHƯA CHẠY · CHỜ LƯỢT ĐẤU GIÁ ĐẦU TIÊN"
                          : auction.auction_status === "active"
                            ? timeLeft > 0
                              ? "THỜI GIAN CÒN LẠI · " + formatAuctionCountdown(timeLeft)
                              : "ĐÃ HẾT GIỜ · ĐANG CHỐT PHIÊN"
                            : "PHIÊN CHƯA SẴN SÀNG · TẠM THỜI CHƯA NHẬN GIÁ"}
                      </div>
                      <label className="auction-bid-input">
                        Mức giá muốn đấu (VNĐ)
                        <input type="number" min={minimumBid} step="1" value={auctionBidAmount} onChange={e=>setAuctionBidAmount(e.target.value)}/>
                        <small>Giá thấp nhất có thể đặt lúc này: {money(minimumBid)}.</small>
                      </label>
                      {selectedPurchaseProduct.seller_id === user.id
                        ? <div className="callout">Đây là tin của bạn. Bạn không thể tự đấu giá sản phẩm của mình.</div>
                        : wallet.available_balance < bidAmount
                          ? <div className="callout">Số dư khả dụng chưa đủ để tạm giữ {money(bidAmount)}. Bạn còn thiếu {money(Math.max(0,bidAmount-Number(wallet.available_balance||0)))}.</div>
                          : <div className="callout">Khi đặt giá thành công, {money(bidAmount)} sẽ được tạm giữ trong ví. Nếu bị trả giá cao hơn, tiền sẽ tự hoàn lại số dư khả dụng.</div>}
                      <button type="button" className="primary full"
                        disabled={auctionBidBusy || !purchasePolicyAgreed || !Number.isSafeInteger(bidAmount) || bidAmount<minimumBid || wallet.available_balance<bidAmount || selectedPurchaseProduct.seller_id===user.id || auction.auction_status==="ended" || !["waiting_first_bid","active"].includes(auction.auction_status) || (auction.auction_status==="active" && timeLeft<=0)}
                        onClick={()=>placeAuctionBid(selectedPurchaseProduct)}>
                        {auctionBidBusy ? "Đang ghi nhận giá..." : !purchasePolicyAgreed ? "Đọc và đồng ý chính sách để đấu" : "Đặt giá " + money(bidAmount)}
                      </button>
                      {wallet.available_balance < bidAmount && <button type="button" className="wallet-topup-cta" onClick={async()=>{setSelectedPurchaseProduct(null);setTab("account");setAccountSection("wallet");await loadWallet(user);}}>
                        <Wallet size={17}/> Nạp tiền vào ví để đấu giá
                      </button>}
                      <div className="auction-bid-history">
                        <b>LỊCH SỬ TRẢ GIÁ GẦN NHẤT</b>
                        {auctionBidHistoryLoading ? <small>Đang tải lịch sử...</small>
                          : auctionBidHistory.length
                            ? auctionBidHistory.map((bid,index)=><div key={bid.created_at+"-"+index}><span>{money(bid.amount)}</span><small>{new Date(bid.created_at).toLocaleString("vi-VN")}</small></div>)
                            : <small>Chưa có lượt trả giá nào.</small>}
                      </div>
                    </>;
                  })()}
                </div>
              )
            ) : (
              !user ? (
                <button type="button" className="primary full" onClick={()=>{setSelectedPurchaseProduct(null);signIn();}}>Đăng nhập để thanh toán</button>
              ) : (
                <>
                  {selectedPurchaseProduct.seller_id === user.id
                    ? <div className="callout">Đây là sản phẩm của chính Gmail đang đăng nhập. Bạn không thể tự mua tin của mình; hãy đổi sang tài khoản mua hàng khác.</div>
                    : Number(wallet.available_balance || 0) < Number(selectedPurchaseProduct.price || 0)
                      ? <div className="callout">Số dư ví chưa đủ. Bạn cần nạp thêm {money(Number(selectedPurchaseProduct.price || 0) - Number(wallet.available_balance || 0))}. Mở Ví & nạp/rút để tạo phiếu QR; Admin sẽ kiểm tra tiền thực nhận rồi cộng ví thủ công.</div>
                      : <div className="callout">Thanh toán bằng số dư ví CHỢGAME. Tiền sẽ được giữ cho đến khi bàn giao hoàn tất.</div>}
                  <button type="button" className="primary full"
                    disabled={busy || !purchasePolicyAgreed || selectedPurchaseProduct.seller_id===user.id || Number(wallet.available_balance||0)<Number(selectedPurchaseProduct.price||0)}
                    onClick={()=>createOrder(selectedPurchaseProduct)}>
                    {busy ? "Đang thanh toán..." : !purchasePolicyAgreed ? "Đọc và đồng ý chính sách để thanh toán" : "Thanh toán bằng ví · " + money(selectedPurchaseProduct.price)}
                  </button>
                  {Number(wallet.available_balance || 0) < Number(selectedPurchaseProduct.price || 0) &&
                    <button type="button" className="wallet-topup-cta" onClick={async()=>{setSelectedPurchaseProduct(null);setTab("account");setAccountSection("wallet");await loadWallet(user);}}>
                      <Wallet size={17}/> Nạp tiền vào ví để mua
                    </button>}
                </>
              )
            )}
          </section>
        </div>
      )}

      {selectedCompletedProduct && (
        <div className="modal-back admin-product-modal-back" role="presentation">
          <section className="modal admin-product-modal completed-product-detail-modal" role="dialog" aria-modal="true" aria-labelledby="completed-product-title">
            <button type="button" className="modal-x" onClick={()=>setSelectedCompletedProduct(null)} aria-label="Đóng hồ sơ hoàn tất"><X/></button>
            <div className="eyebrow">KHO SẢN PHẨM ĐÃ HOÀN TẤT · QUẢN TRỊ</div>
            <h2 id="completed-product-title">{selectedCompletedProduct.product_code || selectedCompletedProduct.order_code || "Hồ sơ giao dịch"}</h2>
            <div className="admin-product-detail-grid">
              <div><small>TÊN GAME / SẢN PHẨM</small><b>{selectedCompletedProduct.game_name || "Sản phẩm"}</b></div>
              <div><small>GIÁ NIÊM YẾT</small><b>{money(selectedCompletedProduct.price)}</b></div>
              <div><small>MÃ ĐƠN</small><b>{selectedCompletedProduct.order_code || selectedCompletedProduct.order_id}</b></div>
              <div><small>TRẠNG THÁI</small><b>ĐÃ HOÀN TẤT</b></div>
            </div>
            <div className="admin-product-detail-section">
              <h3>Mô tả tin đăng đã lưu</h3>
              <div className="admin-product-full-description">{selectedCompletedProduct.description || "Không có mô tả."}</div>
            </div>
            <div className="admin-product-detail-section">
              <h3>Toàn bộ ảnh sản phẩm ({(selectedCompletedProduct.image_urls || []).length})</h3>
              <div className="admin-product-image-grid">
                {(selectedCompletedProduct.image_urls || []).map((path,index)=>{
                  const url=productImageUrl(path);
                  return url ? <a key={path+"-"+index} href={url} target="_blank" rel="noreferrer"><img src={url} alt={"Ảnh giao dịch "+(index+1)}/><small>Ảnh {index+1} · Mở ảnh lớn</small></a> : null;
                })}
              </div>
            </div>
            <div className="admin-product-detail-section">
              <h3>Thông tin đăng nhập game bàn giao</h3>
              {selectedCompletedProduct.credentialsLoading ? <p>Đang tải thông tin đăng nhập bảo mật...</p> : selectedCompletedProduct.credentials ? <div className="admin-product-seller">
                <p><b>Tên đăng nhập:</b> {selectedCompletedProduct.credentials.login_name}</p>
                <p><b>Mật khẩu:</b> {selectedCompletedProduct.credentials.login_password}</p>
                <p><b>Ghi chú:</b> {selectedCompletedProduct.credentials.delivery_note || "Không có"}</p>
              </div> : <p>Hồ sơ cũ chưa có dữ liệu đăng nhập được lưu riêng.</p>}
            </div>
            <div className="admin-product-detail-section">
              <h3>Thông tin người mua</h3>
              <div className="admin-product-seller">
                <p><b>Họ tên:</b> {selectedCompletedProduct.buyer_name || "Chưa cập nhật"}</p>
                <p><b>Số điện thoại:</b> {selectedCompletedProduct.buyer_phone || "—"}</p>
                <p><b>Mã thành viên:</b> <code>{selectedCompletedProduct.buyer_id || "—"}</code></p>
              </div>
            </div>
            <div className="admin-product-detail-section">
              <h3>Thông tin người bán</h3>
              <div className="admin-product-seller">
                <p><b>Họ tên:</b> {selectedCompletedProduct.seller_name || "Chưa cập nhật"}</p>
                <p><b>Số điện thoại:</b> {selectedCompletedProduct.seller_phone || "—"}</p>
                <p><b>Zalo:</b> {selectedCompletedProduct.seller_zalo_phone || "—"}</p>
                <p><b>Mã thành viên:</b> <code>{selectedCompletedProduct.seller_id || "—"}</code></p>
              </div>
            </div>
            <div className="admin-product-detail-section">
              <h3>Thanh toán & quyết toán</h3>
              <p><b>Số tiền giao dịch:</b> {money(selectedCompletedProduct.order_amount)}</p>
              <p><b>Mã nội dung giao dịch:</b> <code>{selectedCompletedProduct.transfer_content || "—"}</code></p>
              <p><b>Phí nền tảng:</b> {selectedCompletedProduct.commission_percent}% · {money(selectedCompletedProduct.commission_amount)}</p>
              <p><b>Người bán được ghi có:</b> {money(selectedCompletedProduct.seller_amount)}</p>
              <p><b>Thời điểm hoàn tất:</b> {selectedCompletedProduct.completed_at ? new Date(selectedCompletedProduct.completed_at).toLocaleString("vi-VN") : "—"}</p>
              <p><b>Admin xác nhận quyết toán:</b> <code>{selectedCompletedProduct.completed_by || "—"}</code></p>
            </div>
          </section>
        </div>
      )}

      {selectedAdminProduct && (
        <div className="modal-back admin-product-modal-back" role="presentation">
          <section className="modal admin-product-modal" role="dialog" aria-modal="true" aria-labelledby="admin-product-modal-title">
            <button type="button" className="modal-x" onClick={()=>setSelectedAdminProduct(null)} aria-label="Đóng chi tiết sản phẩm"><X/></button>
            {(() => {
              const row=selectedAdminProduct;
              const seller=adminData.profiles.find(person=>person.user_id===row.seller_id);
              const imageList=Array.isArray(row.image_urls)?row.image_urls.filter(Boolean).map(productImageUrl):[];
              return <>
                <div className="eyebrow">KIỂM DUYỆT SẢN PHẨM · CHỢGAME</div>
                <h2 id="admin-product-modal-title">{row.product_code||row.id}</h2>
                <div className="admin-product-detail-grid">
                  <div><small>TÊN GAME</small><b>{row.game_name||"Chưa cập nhật"}</b></div>
                  <div><small>{row.listing_type==="auction" ? "GIÁ KHỞI ĐIỂM" : "GIÁ ĐĂNG BÁN"}</small><b>{money(row.price)}</b></div>
                  {row.listing_type==="auction" && <div><small>HÌNH THỨC</small><b>Đấu giá · bước giá {money(row.auction_min_increment)} · đồng hồ đặt lại {row.auction_countdown_minutes} phút</b></div>}
                  <div><small>TRẠNG THÁI</small><b>{row.status==="pending"?"Chờ duyệt":row.status==="approved"?"Đã duyệt":row.status==="rejected"?"Đã từ chối":row.status}</b></div>
                  <div><small>NGÀY ĐĂNG</small><b>{row.created_at?new Date(row.created_at).toLocaleString("vi-VN"):"Không rõ"}</b></div>
                </div>
                <div className="admin-product-detail-section">
                  <h3>Nội dung người bán cung cấp</h3>
                  <div className="admin-product-full-description">{row.description||"Người bán chưa nhập mô tả."}</div>
                </div>
                <div className="admin-product-detail-section">
                  <h3>Thông tin đăng nhập game (nội bộ Admin)</h3>
                  {row.credentialsLoading ? <p>Đang tải thông tin đăng nhập bảo mật...</p> : row.credentials ? <div className="admin-product-seller">
                    <p><b>Tên đăng nhập:</b> {row.credentials.login_name}</p>
                    <p><b>Mật khẩu:</b> {row.credentials.login_password}</p>
                    <p><b>Ghi chú:</b> {row.credentials.delivery_note || "Không có"}</p>
                  </div> : <p>Chưa có thông tin đăng nhập riêng cho sản phẩm này.</p>}
                </div>
                <div className="admin-product-detail-section">
                  <h3>Ảnh sản phẩm ({imageList.length})</h3>
                  {imageList.length ? <div className="admin-product-image-grid">{imageList.map((url,index)=><a key={url+"-"+index} href={url} target="_blank" rel="noreferrer"><img src={url} alt={"Ảnh sản phẩm "+(index+1)}/><small>Ảnh {index+1} · Mở ảnh lớn</small></a>)}</div> : <div className="empty">Tin đăng chưa có ảnh đính kèm.</div>}
                </div>
                <div className="admin-product-detail-section">
                  <h3>Thông tin người đăng</h3>
                  <div className="admin-product-seller">
                    <p><b>Họ tên:</b> {seller?.full_name||"Chưa cập nhật"}</p>
                    <p><b>Số điện thoại:</b> {seller?.phone||"Chưa cập nhật"}</p>
                    <p><b>Zalo:</b> {seller?.zalo_phone||"Chưa cập nhật"}</p>
                    <p><b>Mã thành viên:</b> <code>{row.seller_id}</code></p>
                  </div>
                </div>
                {row.rejection_reason && <div className="callout">Lý do từ chối trước đó: {row.rejection_reason}</div>}
                <div className="admin-product-review-actions">
                  {row.status==="pending" ? <>
                    <button type="button" className="primary" onClick={async()=>{
                      if(!window.confirm("Bạn đã kiểm tra nội dung và ảnh của "+(row.product_code||"tin đăng")+"? Xác nhận duyệt sản phẩm này?"))return;
                      const {error}=await supabase.rpc("chogame_admin_moderate_product",{p_product_id:row.id,p_decision:"approved",p_reason:null});
                      if(error){setNotice("Duyệt sản phẩm thất bại: "+error.message);return;}
                      setSelectedAdminProduct(null);setNotice("Đã duyệt sản phẩm "+(row.product_code||"")+" và lưu lịch sử xác nhận.");await loadAdminData();await loadProducts();
                    }}><CheckCheck size={16}/> Duyệt sản phẩm</button>
                    <button type="button" onClick={async()=>{
                      const reason=window.prompt("Nhập lý do từ chối sản phẩm:");
                      if(reason===null)return;
                      if(!reason.trim()){setNotice("Cần nhập lý do từ chối.");return;}
                      const {error}=await supabase.rpc("chogame_admin_moderate_product",{p_product_id:row.id,p_decision:"rejected",p_reason:reason.trim()});
                      if(error){setNotice("Từ chối sản phẩm thất bại: "+error.message);return;}
                      setSelectedAdminProduct(null);setNotice("Đã lưu tin vào lịch sử từ chối và gửi lý do cho người bán.");await loadAdminData();await loadProducts();
                    }}><X size={16}/> Từ chối · Nhập lý do</button>
                  </> : <div className="callout">Tin đăng đang ở trạng thái <b>{row.status==="approved"?"Đã duyệt":row.status==="rejected"?"Đã từ chối":row.status==="removed"?"Đã xóa":row.status}</b>. Lịch sử vẫn được giữ để tra cứu.</div>}
                  {row.status!=="sold" && row.status!=="removed" && <button type="button" className="danger" onClick={async()=>{
                    const reason=window.prompt("Nhập lý do vi phạm và xóa tin khỏi sàn:");
                    if(reason===null)return;
                    if(reason.trim().length<5){setNotice("Lý do xóa cần ít nhất 5 ký tự.");return;}
                    const {error}=await supabase.rpc("chogame_admin_remove_product",{p_product_id:row.id,p_reason:reason.trim()});
                    if(error){setNotice("Không xóa được tin: "+error.message);return;}
                    setSelectedAdminProduct(null);setNotice("Đã xóa tin khỏi sàn, gửi lý do cho người bán và lưu nhật ký kiểm duyệt.");await loadAdminData();await loadProducts();
                  }}><X size={16}/> Xóa vi phạm · Nhập lý do</button>}
                </div>
              </>;
            })()}
          </section>
        </div>
      )}

      {selectedAdminOrder && (
        <div className="modal-back admin-product-modal-back" role="presentation">
          <section className="modal admin-product-modal admin-order-detail-modal" role="dialog" aria-modal="true" aria-labelledby="admin-order-modal-title">
            <button type="button" className="modal-x" onClick={()=>{setSelectedAdminOrder(null);setViolationDefaultingParty("");setTimeoutDefaultingParty("");}} aria-label="Đóng chi tiết đơn hàng"><X/></button>
            <div className="eyebrow">HỒ SƠ GIAO DỊCH · KHU VỰC ADMIN</div>
            <h2 id="admin-order-modal-title">{selectedAdminOrder.order_code || "Đơn hàng"}</h2>
            <div className="admin-product-detail-grid">
              <div><small>MÃ ĐƠN</small><b>{selectedAdminOrder.order_code || selectedAdminOrder.id || "—"}</b></div>
              <div><small>SẢN PHẨM</small><b>{selectedAdminOrder.game_name || "Sản phẩm"}</b></div>
              <div><small>GIÁ TRỊ</small><b>{money(selectedAdminOrder.amount || selectedAdminOrder.escrow?.gross_amount)}</b></div>
              <div><small>TRẠNG THÁI ĐƠN</small><b>{selectedAdminOrder.status || selectedAdminOrder.escrow?.status || "—"}</b></div>
            </div>
            <div className="admin-product-detail-section">
              <h3>Thông tin người mua</h3>
              <p><b>Họ tên:</b> {selectedAdminOrder.buyer_name || "Chưa cập nhật"}</p>
              <p><b>Mã tài khoản:</b> <code>{selectedAdminOrder.buyer_id || "—"}</code></p>
            </div>
            <div className="admin-product-detail-section">
              <h3>Thông tin người bán</h3>
              <p><b>Họ tên:</b> {selectedAdminOrder.seller_name || "Chưa cập nhật"}</p>
              <p><b>Mã tài khoản:</b> <code>{selectedAdminOrder.seller_id || "—"}</code></p>
            </div>
            <div className="admin-order-chat-section">
              <div className="row-between"><div><div className="eyebrow">GIÁM SÁT CHAT RIÊNG</div><h3>Hội thoại của đơn</h3></div><button type="button" onClick={()=>loadOrderChat(selectedAdminOrder.id,true)}><RefreshCw size={14}/> Tải lại</button></div>
              {orderChatWarning ? <div className="order-chat-warning admin-warning-banner"><strong>⚠ CẢNH BÁO ĐANG HIỂN THỊ CHO HAI BÊN</strong><span>{orderChatWarning}</span></div> : <div className="order-chat-warning admin-warning-banner"><small>Chưa có cảnh báo nào được gửi cho đơn này.</small></div>}
              <div className="order-chat-messages admin-order-chat-messages">
                {orderChatLoading && activeOrderChatId!==selectedAdminOrder.id
                  ? <div className="order-chat-empty">Đang tải lịch sử chat...</div>
                  : activeOrderChatId!==selectedAdminOrder.id
                    ? <div className="order-chat-empty">Chưa tải lịch sử của đơn này. Bấm “Tải lại”.</div>
                    : orderChatMessages.map(message=><div key={message.id} className={"order-chat-message "+(message.sender_id===selectedAdminOrder.buyer_id?"buyer-message":"seller-message")}>
                        <small>{message.sender_id===selectedAdminOrder.buyer_id?"NGƯỜI MUA":message.sender_id===selectedAdminOrder.seller_id?"NGƯỜI BÁN":"HỆ THỐNG"} · {new Date(message.created_at).toLocaleString("vi-VN")}</small>
                        <p>{message.body}</p>
                      </div>)}
                {activeOrderChatId===selectedAdminOrder.id && !orderChatLoading && !orderChatMessages.length && <div className="order-chat-empty">Đơn này chưa có tin nhắn được gửi thành công.</div>}
              </div>
              {orderChatBlocks.length>0 && <div className="blocked-message-log">
                <b>NHẬT KÝ TIN NHẮN BỊ CHẶN · {orderChatBlocks.length}</b>
                {orderChatBlocks.map(item=><div key={item.id}><small>{item.block_reason} · {new Date(item.created_at).toLocaleString("vi-VN")}</small><p>{item.attempted_body}</p></div>)}
              </div>}
              {selectedAdminOrder.escrow && ["held","awaiting_admin_release","disputed"].includes(selectedAdminOrder.escrow.status) && <>
                <div className="admin-violation-panel">
                  <div className="admin-violation-panel-heading"><b>PHÂN XỬ ĐƠN DO VI PHẠM</b><small>Đọc lịch sử chat và nhật ký tin nhắn bị chặn trước khi chọn bên vi phạm. Hệ thống không tự kết luận.</small></div>
                  <label className="admin-moderation-field">Nội dung cảnh báo / lý do phân xử
                    <textarea rows="3" maxLength="1000" value={orderAdminReason} onChange={e=>setOrderAdminReason(e.target.value)} placeholder="Ghi rõ nội dung vi phạm, bằng chứng và căn cứ kết luận..."/>
                  </label>
                  <div className="admin-order-moderation-actions"><button type="button" onClick={()=>adminWarnOrder(selectedAdminOrder)}>Gửi cảnh báo màu vàng</button></div>
                  <div className="admin-adjudication-choices">
                    <b>Admin xác định bên vi phạm</b>
                    <label className={violationDefaultingParty==="buyer"?"selected":""}><input type="radio" name="violation-defaulting-party" checked={violationDefaultingParty==="buyer"} onChange={()=>setViolationDefaultingParty("buyer")}/><span><strong>Người mua vi phạm</strong><small>Người bán nhận tiền sau khi trừ 5% phí sàn. Không phạt người bán.</small></span></label>
                    <label className={violationDefaultingParty==="seller"?"selected":""}><input type="radio" name="violation-defaulting-party" checked={violationDefaultingParty==="seller"} onChange={()=>setViolationDefaultingParty("seller")}/><span><strong>Người bán vi phạm</strong><small>Hoàn đủ 100% cho người thắng; người bán chịu phạt riêng 5% giá trị đơn nộp cho CHỢGAME. Thu từ số dư khả dụng, thiếu ghi công nợ; không trừ vào tiền hoàn.</small></span></label>
                  </div>
                  {violationDefaultingParty==="buyer" && <div className="admin-timeout-preview"><span>Người bán nhận: <b>{money(selectedAdminOrder.escrow.seller_amount)}</b></span><span>Phí sàn 5%: <b>{money(selectedAdminOrder.escrow.commission_amount)}</b></span><span>Hoàn người mua: <b>{money(0)}</b></span></div>}
                  {violationDefaultingParty==="seller" && <div className="admin-timeout-preview"><span>Hoàn người thắng 100%: <b>{money(selectedAdminOrder.escrow.gross_amount)}</b></span><span>Phạt riêng nộp sàn 5%: <b>{money(Math.round(Number(selectedAdminOrder.escrow.gross_amount||0)*0.05))}</b></span><span>Số dư người bán: <b>{money(adminData.wallet_accounts.find(item=>item.user_id===selectedAdminOrder.seller_id)?.available_balance||0)}</b></span><span>Thiếu sẽ ghi nhận công nợ; không trừ tiền hoàn người thắng.</span></div>}
                  <button type="button" className="danger admin-timeout-submit" disabled={violationBusy||!violationDefaultingParty||orderAdminReason.trim().length<5} onClick={()=>adminTerminateOrderViolation(selectedAdminOrder,violationDefaultingParty)}>{violationBusy?"Đang công bố...":"Công bố kết quả & xử lý vi phạm"}</button>
                  <small className="admin-violation-panel-note">Nếu người bán vi phạm: người thắng nhận lại đủ 100% giá trị đơn; người bán chịu phạt riêng 5% giá trị đơn nộp cho CHỢGAME. Khoản phạt được thu từ số dư khả dụng, thiếu thì ghi nhận công nợ. Đơn bị hoàn không tính thêm phí hoa hồng giao dịch 5%.</small>
                </div>
              </>}
              {selectedAdminOrder.escrow?.status==="disputed" && <div className="admin-timeout-panel">
                <div className="admin-timeout-heading"><b>PHÂN XỬ QUÁ HẠN 24 GIỜ · CHƯA ĐỦ XÁC NHẬN</b><p>Hệ thống chỉ ghi nhận quá hạn. Admin phải xem chat, thời điểm bàn giao và tự công bố bên chịu trách nhiệm; chưa tự động hoàn tiền hoặc phạt.</p></div>
                <div className="admin-timeout-party-status"><span>Người mua: <b>{selectedAdminOrder.escrow.buyer_confirmed?"Đã xác nhận":"Chưa xác nhận"}</b></span><span>Người bán: <b>{selectedAdminOrder.escrow.seller_confirmed?"Đã xác nhận":"Chưa xác nhận"}</b></span></div>
                <div className="admin-adjudication-choices">
                  <b>Admin xác định bên chịu trách nhiệm</b>
                  <label className={timeoutDefaultingParty==="seller"?"selected":""}><input type="radio" name="timeout-defaulting-party" checked={timeoutDefaultingParty==="seller"} onChange={()=>setTimeoutDefaultingParty("seller")} disabled={selectedAdminOrder.escrow.seller_confirmed}/><span><strong>Người bán không xác nhận / chịu trách nhiệm</strong><small>Hoàn 100% tiền đơn cho người mua; phạt người bán 5% giá trị đơn từ số dư khả dụng, phần thiếu ghi nhận công nợ.</small></span></label>
                  <label className={timeoutDefaultingParty==="buyer"?"selected":""}><input type="radio" name="timeout-defaulting-party" checked={timeoutDefaultingParty==="buyer"} onChange={()=>setTimeoutDefaultingParty("buyer")} disabled={selectedAdminOrder.escrow.buyer_confirmed}/><span><strong>Người mua không xác nhận / chịu trách nhiệm</strong><small>Người bán nhận tiền sau khi trừ phí sàn 5%; người mua bị phạt thêm 5% giá trị đơn từ số dư khả dụng, phần thiếu ghi nhận công nợ.</small></span></label>
                </div>
                <label className="admin-timeout-reason">Lý do và căn cứ kết luận của Admin · Bắt buộc
                  <textarea rows="3" maxLength="1000" value={timeoutAdminReason} onChange={e=>setTimeoutAdminReason(e.target.value)} placeholder="Ghi căn cứ từ tin nhắn, tình trạng bàn giao và bên chưa xác nhận (ít nhất 10 ký tự)..."/>
                </label>
                {timeoutDefaultingParty==="seller" && <div className="admin-timeout-preview"><span>Hoàn người mua 100%: <b>{money(selectedAdminOrder.escrow.gross_amount)}</b></span><span>Phạt người bán 5%: <b>{money(Math.round(Number(selectedAdminOrder.escrow.gross_amount||0)*0.05))}</b></span><span>Số dư khả dụng người bán: <b>{money(adminData.wallet_accounts.find(item=>item.user_id===selectedAdminOrder.seller_id)?.available_balance||0)}</b></span></div>}
                {timeoutDefaultingParty==="buyer" && <div className="admin-timeout-preview"><span>Người bán nhận: <b>{money(selectedAdminOrder.escrow.seller_amount)}</b></span><span>Phí sàn: <b>{money(selectedAdminOrder.escrow.commission_amount)}</b></span><span>Phạt người mua 5%: <b>{money(Math.round(Number(selectedAdminOrder.escrow.gross_amount||0)*0.05))}</b></span><span>Số dư khả dụng người mua: <b>{money(adminData.wallet_accounts.find(item=>item.user_id===selectedAdminOrder.buyer_id)?.available_balance||0)}</b></span></div>}
                <button type="button" className="primary admin-timeout-submit" disabled={escrowActionBusy||!timeoutDefaultingParty||timeoutAdminReason.trim().length<10} onClick={()=>adminResolveOrderTimeout(selectedAdminOrder,timeoutDefaultingParty)}>{escrowActionBusy?"Đang công bố...":"Công bố kết quả phân xử quá hạn"}</button>
              </div>}
            </div>
            <div className="admin-product-detail-section">
              <h3>Thông tin thanh toán & giữ tiền</h3>
              <p><b>Phương thức:</b> Thanh toán bằng số dư ví CHỢGAME</p>
              <p><b>Nội dung đối soát:</b> <code>{selectedAdminOrder.transfer_content || "—"}</code></p>
              {selectedAdminOrder.escrow ? <>
                <p><b>Tiền giữ:</b> {selectedAdminOrder.escrow.status}</p>
                <p><b>Người mua xác nhận:</b> {selectedAdminOrder.escrow.buyer_confirmed ? "Đã xác nhận nhận tài khoản" : "Chưa xác nhận"}</p>
                <p><b>Người bán xác nhận:</b> {selectedAdminOrder.escrow.seller_confirmed ? "Đã xác nhận bàn giao" : "Chưa xác nhận"}</p>
                <p><b>Phí nền tảng:</b> {selectedAdminOrder.escrow.commission_percent}% · {money(selectedAdminOrder.escrow.commission_amount)}</p>
                <p><b>Người bán nhận:</b> {money(selectedAdminOrder.escrow.seller_amount)}</p>
              </> : <p>Chưa có bản ghi giữ tiền cho đơn này.</p>}
              {selectedAdminOrder.created_at && <p><b>Ngày tạo:</b> {new Date(selectedAdminOrder.created_at).toLocaleString("vi-VN")}</p>}
              {selectedAdminOrder.handover_deadline_at && <p><b>Hạn xác nhận bàn giao:</b> {new Date(selectedAdminOrder.handover_deadline_at).toLocaleString("vi-VN")}</p>}
            </div>
            {selectedAdminOrder.escrow && <div className="admin-product-review-actions admin-escrow-decision-actions">
              {renderAdminPayoutPanel(selectedAdminOrder.escrow)}
              {renderAdminRefundPanel(selectedAdminOrder.escrow)}
              {selectedAdminOrder.escrow.status==="held" && (
                <button type="button" className="danger" onClick={()=>adminRefundEscrow(selectedAdminOrder.escrow)}>Đưa vào quy trình hoàn tiền 100%</button>
              )}
              {selectedAdminOrder.escrow.status==="disputed" && (
                <small className="admin-timeout-footer-note">Đơn quá hạn chưa đủ hai xác nhận: chọn một trong hai phương án hoàn tiền ở khung xử lý phía trên.</small>
              )}
            </div>}
          </section>
        </div>
      )}

      {auctionWinnerNotice && !isAdminRoute && (
        <div className="modal-back chogame-flow-modal-back" role="presentation">
          <section className="modal chogame-flow-modal" role="dialog" aria-modal="true" aria-labelledby="auction-winner-title">
            <div className="chogame-flow-modal-icon"><CheckCircle2 size={34}/></div>
            <div className="eyebrow">KẾT QUẢ PHIÊN ĐẤU GIÁ</div>
            <h2 id="auction-winner-title">CHÚC MỪNG BẠN ĐÃ ĐẤU GIÁ THÀNH CÔNG!</h2>
            <p>Bạn là người thắng đấu giá. Mở chi tiết đơn để trao đổi với người bán trong chat được Admin giám sát, xem thông tin bàn giao và kiểm tra quyền kiểm soát tài khoản trong 24 giờ. Tiền trúng đấu giá đang được CHỢGAME tạm giữ.</p>
            <div className="chogame-flow-modal-summary">
              <span>{auctionWinnerNotice.product?.game_name || "Tài khoản game"}</span>
              <small>Mã đơn: {auctionWinnerNotice.order_code || auctionWinnerNotice.id}</small>
            </div>
            <button type="button" className="primary full" onClick={() => {
              setTab("orders");
              loadOrderChat(auctionWinnerNotice.id, false, auctionWinnerNotice.moderation_warning || "");
              setAuctionWinnerNotice(null);
              setExpandedOrderId(auctionWinnerNotice.id);
            }}><MessageCircle size={17}/> Mở chi tiết đơn & chat</button>
            <button type="button" className="secondary full" onClick={() => setAuctionWinnerNotice(null)}>Đóng thông báo</button>
          </section>
        </div>
      )}

      {handoverSuccessNotice && !isAdminRoute && (
        <div className="modal-back chogame-flow-modal-back" role="presentation">
          <section className="modal chogame-flow-modal" role="dialog" aria-modal="true" aria-labelledby="handover-success-title">
            <div className="chogame-flow-modal-icon"><CheckCircle2 size={34}/></div>
            <div className="eyebrow">{handoverSuccessNotice.type === "completed" ? "CHỢGAME · GIAO DỊCH HOÀN TẤT" : "CHỢGAME · HAI BÊN ĐÃ XÁC NHẬN"}</div>
            <h2 id="handover-success-title">{handoverSuccessNotice.type === "completed" ? "CHÚC MỪNG GIAO DỊCH THÀNH CÔNG!" : "CHÚC MỪNG HAI BÊN ĐÃ XÁC NHẬN BÀN GIAO!"}</h2>
            <p>{handoverSuccessNotice.type === "completed"
              ? "CHỢGAME đã ghi nhận Admin chuyển tiền cho người bán và lưu ảnh chứng từ. Giao dịch hoàn tất, cảm ơn hai bên đã sử dụng sàn."
              : "Cả người mua và người bán đã xác nhận. Tiền vẫn được CHỢGAME tạm giữ; Admin sẽ kiểm tra và thực hiện chuyển khoản cho người bán trước khi đánh dấu hoàn tất."}</p>
            <div className="chogame-flow-modal-summary">
              <span>{handoverSuccessNotice.order.product?.game_name || "Tài khoản game"}</span>
              <small>Mã đơn: {handoverSuccessNotice.order.order_code || handoverSuccessNotice.order.id}</small>
            </div>
            <button type="button" className="primary full" onClick={() => setHandoverSuccessNotice(null)}>Đã hiểu</button>
          </section>
        </div>
      )}

      {depositModalOpen && depositTicket && (
        <div className="modal-back deposit-modal-back" role="presentation">
          <section className="modal deposit-modal" role="dialog" aria-modal="true" aria-labelledby="deposit-modal-title">
            <button type="button" className="modal-x deposit-modal-x" onClick={()=>setDepositModalOpen(false)} aria-label="Đóng phiếu nạp">×</button>
            <div className="eyebrow">NẠP TIỀN · QR RIÊNG TỪNG GIAO DỊCH</div>
            <h2 id="deposit-modal-title">Phiếu nạp {depositTicket.request_code || depositTicket.transfer_content}</h2>
            <div className="deposit-ticket">
              {["pending", "reported"].includes(depositTicket.status) && <img className="deposit-qr" src={depositTicket.qr_url} alt="QR chuyển khoản động CHỢGAME"/>}
              {depositTicket.status === "pending" && depositTicket.provider === "sepay" && <div className="callout"><ShieldCheck size={17}/> SEPAY TỰ ĐỘNG XÁC NHẬN: Chuyển đúng số tiền và nội dung QR vào tài khoản hiển thị. Khi SePay báo tiền vào và giao dịch khớp mã, hệ thống tự cộng ví. Không gửi ảnh biên lai, không chuyển tiền lần hai. Nếu trạng thái chưa đổi, nhấn “Kiểm tra trạng thái” sau khi chuyển.</div>}
              {depositTicket.status === "pending" && depositTicket.provider !== "sepay" && <div className="callout"><ShieldCheck size={17}/> QUAN TRỌNG: Chuyển đúng số tiền và nội dung QR. Sau khi chuyển, tải ảnh biên lai ngân hàng của chính bạn lên bên dưới rồi mới được bấm “Đã chuyển khoản”. Admin sẽ đối soát tiền thực nhận trước khi cộng ví.</div>}
              {depositTicket.status === "reported" && <div className="callout"><ShieldCheck size={17}/> Đã báo chuyển khoản thành công. Vui lòng chờ quản trị viên kiểm tra giao dịch thực nhận và xác nhận cộng tiền vào ví.</div>}
              <p><b>Người nạp:</b> {depositTicket.payer_full_name || profile.full_name || user.user_metadata?.full_name || "Chưa cập nhật"}</p>
              <p><b>Số điện thoại:</b> {depositTicket.payer_phone || profile.phone || "Chưa cập nhật"}</p>
              <p><b>Số tiền:</b> {money(depositTicket.amount)}</p>
              <p><b>Ngân hàng:</b> {depositTicket.bank_code} · <b>Chủ tài khoản:</b> {depositTicket.account_name}</p>
              <p><b>Nội dung bắt buộc:</b> <code>{depositTicket.transfer_content}</code></p>
              {depositTicket.status === "confirmed"
                ? <div className="callout">Đã nhận đủ tiền và cộng {money(depositTicket.amount)} vào ví CHỢGAME.</div>
                : depositTicket.status === "rejected"
                  ? <div className="callout">Phiếu bị từ chối. Lý do: {depositTicket.admin_note || "Admin chưa ghi lý do."}</div>
                  : null}
              {depositTicket.status === "pending" && depositTicket.provider !== "sepay" && <label className="admin-payout-upload deposit-proof-upload">
                <span><ImageIcon size={16}/> {depositProofFiles[depositTicket.id]?.name || "Tải ảnh biên lai chuyển khoản của bạn (JPG, PNG, WEBP · tối đa 5 MB)"}</span>
                <input type="file" accept="image/jpeg,image/png,image/webp" disabled={walletBusy}
                  onChange={event=>{
                    const file=event.target.files?.[0]||null;
                    if(!file)return;
                    if(!["image/jpeg","image/png","image/webp"].includes(file.type)||file.size>5*1024*1024){
                      setNotice("Ảnh biên lai phải là JPG, PNG hoặc WEBP và không quá 5 MB.");
                      event.target.value="";return;
                    }
                    setDepositProofFiles(current=>({...current,[depositTicket.id]:file}));
                  }}/>
              </label>}
              <div className="admin-actions">
                <button type="button" onClick={()=>navigator.clipboard?.writeText(depositTicket.transfer_content)}>Sao chép nội dung</button>
                <button type="button" onClick={()=>loadWallet(user)}>Kiểm tra trạng thái</button>
                {depositTicket.status === "pending" && depositTicket.provider !== "sepay" && <button type="button" className="primary" disabled={walletBusy||!depositProofFiles[depositTicket.id]} onClick={()=>reportWalletDeposit(depositTicket)}>{walletBusy?"Đang gửi xác nhận...":!depositProofFiles[depositTicket.id]?"Tải biên lai để mở xác nhận":"TÔI XÁC NHẬN ĐÃ CHUYỂN KHOẢN"}</button>}
                {depositTicket.status === "pending" && <button type="button" disabled={walletBusy} onClick={()=>closeWalletDeposit(depositTicket)}>{walletBusy?"Đang đóng...":"Đóng phiếu / Đổi số tiền"}</button>}
              </div>
            </div>
          </section>
        </div>
      )}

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
          <div className="modal google-auth-modal">
            <button
              className="modal-x"
              onClick={() => setAuthOpen(false)}
              aria-label="Đóng"
            >
              <X />
            </button>
            <div className="eyebrow">THÀNH VIÊN CHỢGAME</div>
            <h2>Đăng nhập bằng Gmail</h2>
            <p className="muted">Dùng tài khoản Google có sẵn. Không cần tạo mật khẩu CHỢGAME và không cần xác nhận qua email.</p>
            <button
              type="button"
              className="google-signin-button"
              disabled={busy}
              onClick={signInWithGoogle}
            >
              <span className="google-g" aria-hidden="true">G</span>
              {busy ? "Đang chuyển đến Google..." : "Tiếp tục với Google"}
            </button>
            <small className="muted">Lần đầu đăng nhập, CHỢGAME tự tạo tài khoản thành viên cho Gmail này.</small>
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
            <h2>{form.listingType==="auction"?"Chính sách đăng đấu giá":"Chính sách đăng bán"}</h2>

            <div className="policy-text">
              <p>1. Người đăng cam kết có quyền chuyển nhượng tài khoản và chịu trách nhiệm về toàn bộ nội dung, hình ảnh, tên game, máy chủ, nhân vật, cấp độ, vật phẩm, tình trạng, tên đăng nhập và mật khẩu đã cung cấp.</p>
              <p>2. Thông tin phải đúng thực tế, đầy đủ, không che giấu tài khoản bị khóa, hạn chế, tranh chấp, thiếu vật phẩm hoặc bất kỳ lỗi nào đã biết. Không dùng ảnh cũ, ảnh chỉnh sửa gây hiểu nhầm hoặc mô tả sai.</p>
              <p>3. Không đăng mật khẩu, OTP, mã khôi phục, thông tin liên hệ hoặc dữ liệu riêng tư trong nội dung công khai. Thông tin đăng nhập được lưu riêng và chỉ cấp cho người có quyền trong giao dịch cùng Admin phục vụ kiểm tra.</p>
              <p>4. Người đăng phải duy trì quyền truy cập, không thu hồi, đổi mật khẩu, đổi email bảo mật hoặc can thiệp khiến người thắng không thể kiểm soát tài khoản trong thời gian kiểm tra 24 giờ.</p>
              {form.listingType==="auction" ? <>
                <p><b>5. Trách nhiệm người đăng đấu giá:</b> Khi phiên kết thúc, thông tin tài khoản được hiển thị riêng cho người thắng để kiểm tra. Nếu Admin xác minh thông tin đăng/bàn giao sai hoặc không đúng mô tả, CHỢGAME hoàn đủ 100% tiền trúng đấu giá cho người thắng; người đăng bị phạt riêng 5% giá trị đơn nộp cho sàn. Khoản phạt được khấu trừ từ số dư khả dụng, phần thiếu ghi nhận công nợ; tuyệt đối không trừ vào khoản 100% hoàn cho người thắng.</p>
                <p><b>6. Giữ tiền và thời hạn kiểm tra:</b> CHỢGAME tạm giữ toàn bộ tiền trúng đấu giá, không chuyển cho người đăng trong thời gian người thắng kiểm tra. Người thắng có 24 giờ để đăng nhập, kiểm soát tài khoản hoặc báo sự cố kèm bằng chứng trong chat của đơn. Chỉ xử lý giải ngân sau khi việc bàn giao được xác nhận và không còn tranh chấp.</p>
                <p><b>7. Trách nhiệm người thắng:</b> Người thắng phải kiểm tra tài khoản trong 24 giờ. Nếu thông tin sai hoặc tài khoản có lỗi tồn tại trước bàn giao, không bấm xác nhận; hãy báo sàn trước khi hết hạn. Khi đã xác nhận kiểm soát được tài khoản, người thắng chấp nhận tình trạng tài khoản tại thời điểm bàn giao và tự chịu rủi ro phát sinh sau đó do việc sử dụng, thay đổi hoặc để lộ thông tin từ phía mình, trừ gian lận có trước của người đăng được chứng minh.</p>
              </> : <>
                <p>5. Người mua phải kiểm tra tài khoản trước khi xác nhận. Nếu phát hiện thông tin sai, cần báo trong chat và gửi bằng chứng để Admin xem xét.</p>
                <p>6. Tranh chấp được Admin xem xét theo bằng chứng và chính sách hoàn tiền công bố; phí sàn 5% chỉ áp dụng theo quy định giao dịch đã công bố.</p>
              </>}
              <p>{form.listingType==="auction"?"8. Giao dịch đấu giá thành công: sàn thu hoa hồng 5% từ khoản người đăng nhận. Trường hợp người đăng bị xác định vi phạm và đơn phải hoàn 100%, không thu hoa hồng giao dịch; thay vào đó người đăng chịu khoản phạt riêng 5% giá trị đơn nộp cho sàn.":"7. CHỢGAME áp dụng phí sàn 5% theo quy định giao dịch đã công bố."}</p>
              <p>Việc chuyển nhượng phải tuân thủ điều khoản của nhà phát hành game và nhà cung cấp tài khoản.</p>
            </div>

            <label className="agree">
              <input
                type="checkbox"
                checked={agreed}
                onChange={e => setAgreed(e.target.checked)}
              />
              {form.listingType==="auction"?"Tôi đã đọc, cam kết đăng đúng thông tin và đồng ý chịu trách nhiệm theo chính sách đăng đấu giá của CHỢGAME.":"Tôi đã đọc và đồng ý chính sách đăng bán."}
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

class CHOGAMEErrorBoundary extends React.Component {
  constructor(props) {
    super(props);
    this.state = { hasError: false };
  }

  static getDerivedStateFromError() {
    return { hasError: true };
  }

  componentDidCatch(error, info) {
    console.error("CHOGAME render error:", error, info);
  }

  render() {
    if (this.state.hasError) {
      return (
        <main style={{
          minHeight: "100vh",
          display: "grid",
          placeItems: "center",
          padding: "24px",
          color: "#f4dfb4",
          background: "#100b09",
          fontFamily: "Arial, sans-serif",
          textAlign: "center"
        }}>
          <section style={{maxWidth: "520px", border: "1px solid #8a5a2b", borderRadius: "16px", padding: "28px", background: "#1a100d"}}>
            <h2>CHỢGAME gặp sự cố khi mở nội dung</h2>
            <p style={{color: "#c8b49c"}}>Dữ liệu trang chưa hiển thị được. Tài khoản và giao dịch không bị xóa.</p>
            <button
              type="button"
              onClick={() => window.location.assign("/")}
              style={{padding: "12px 20px", border: 0, borderRadius: "9px", color: "#fff", background: "#ad321f", cursor: "pointer"}}
            >Quay về trang chủ</button>
          </section>
        </main>
      );
    }
    return this.props.children;
  }
}

createRoot(document.getElementById("root")).render(
  <CHOGAMEErrorBoundary><App /></CHOGAMEErrorBoundary>
);