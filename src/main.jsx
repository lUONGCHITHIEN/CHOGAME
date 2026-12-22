
import React, { useMemo, useState, useEffect, useCallback } from "react";
import { createRoot } from "react-dom/client";
import { createClient } from "@supabase/supabase-js";
import {
  Home, PlusCircle, ClipboardList, UserRound, Search,
  ShieldCheck, Menu, X, Upload, LogIn, LogOut,
  Package, ChevronRight, Info, Filter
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
