import React from "react";
import {
  Apple,
  Archive,
  Award,
  Beef,
  Blend,
  BookOpen,
  CalendarDays,
  Carrot,
  ChefHat,
  Coffee,
  Cookie,
  CupSoda,
  Droplet,
  Drumstick,
  Egg,
  Fan,
  Fish,
  Flame,
  Folder,
  FolderOpen,
  Home,
  Hourglass,
  Leaf,
  Microwave,
  Milk,
  Nut,
  Package,
  Refrigerator,
  Salad,
  Search,
  Snowflake,
  Soup,
  Sparkles,
  ThermometerSnowflake,
  Utensils,
  UtensilsCrossed,
  Waves,
  Wheat,
  Wind,
  Zap,
} from "lucide-react";
import type { FoodCategoryGroup, InventoryItem } from "../domain/types";

export interface SFSymbolProps {
  name: string;
  size?: number;
  className?: string;
  strokeWidth?: number;
}

export function SFSymbol({ name, size = 18, className = "", strokeWidth = 1.9 }: SFSymbolProps) {
  const props = { size, className, strokeWidth };
  switch (name) {
    case "refrigerator":
    case "refrigerator.fill":
      return <Refrigerator {...props} />;
    case "thermometer.low":
    case "thermometer.snowflake":
      return <ThermometerSnowflake {...props} />;
    case "snowflake":
      return <Snowflake {...props} />;
    case "cabinet":
    case "archivebox":
      return <Archive {...props} />;
    case "book":
    case "book.closed":
      return <BookOpen {...props} />;
    case "calendar":
      return <CalendarDays {...props} />;
    case "frying.pan":
    case "frying.pan.fill":
    case "cooktop":
      return <ChefHat {...props} />;
    case "magnifyingglass":
      return <Search {...props} />;
    case "sparkles":
      return <Sparkles {...props} />;
    case "flame":
    case "flame.fill":
      return <Flame {...props} />;
    case "hourglass":
      return <Hourglass {...props} />;
    case "drop":
    case "drop.fill":
    case "drop.halffull":
      return <Droplet {...props} />;
    case "shippingbox":
    case "shippingbox.fill":
      return <Package {...props} />;
    case "fan":
    case "fan.fill":
      return <Fan {...props} />;
    case "house":
    case "house.fill":
      return <Home {...props} />;
    case "wind":
      return <Wind {...props} />;
    case "microwave":
      return <Microwave {...props} />;
    case "oven":
      return <Zap {...props} />;
    case "blender":
      return <Blend {...props} />;
    case "waterbottle":
      return <CupSoda {...props} />;
    case "cup.and.saucer":
    case "cup.and.saucer.fill":
    case "mug":
      return <Coffee {...props} />;
    case "humidifier.and.droplets":
    case "washer.fill":
      return <Waves {...props} />;
    case "fork.knife":
      return <Utensils {...props} />;
    case "carrot":
    case "carrot.fill":
      return <Carrot {...props} />;
    case "fish":
    case "fish.fill":
      return <Fish {...props} />;
    case "bird":
    case "bird.fill":
      return <Drumstick {...props} />;
    case "meat":
      return <Beef {...props} />;
    case "egg":
      return <Egg {...props} />;
    case "milk":
      return <Milk {...props} />;
    case "leaf":
    case "leaf.fill":
      return <Leaf {...props} />;
    case "apple":
      return <Apple {...props} />;
    case "grain":
      return <Wheat {...props} />;
    case "nut":
      return <Nut {...props} />;
    case "soup":
      return <Soup {...props} />;
    case "salad":
      return <Salad {...props} />;
    case "cookie":
      return <Cookie {...props} />;
    case "folder":
      return <Folder {...props} />;
    case "folder.open":
      return <FolderOpen {...props} />;
    case "award":
      return <Award {...props} />;
    default:
      return <UtensilsCrossed {...props} />;
  }
}

export function iconForFoodGroup(group: FoodCategoryGroup, name = ""): {
  symbol: string;
  bg: string;
  fg: string;
} {
  const n = name.toLowerCase();
  if (n.includes("蛋")) return { symbol: "egg", bg: "rgba(217, 159, 60, 0.16)", fg: "#B57B1C" };
  if (n.includes("奶") || n.includes("酸奶") || n.includes("芝士")) {
    return { symbol: "milk", bg: "rgba(78, 127, 163, 0.15)", fg: "#4E7FA3" };
  }
  switch (group) {
    case "meat":
      return { symbol: "meat", bg: "rgba(181, 86, 74, 0.15)", fg: "#A94A3E" };
    case "poultry":
      return { symbol: "bird", bg: "rgba(196, 126, 72, 0.15)", fg: "#A76532" };
    case "seafood":
      return { symbol: "fish", bg: "rgba(59, 139, 140, 0.15)", fg: "#307A7B" };
    case "vegetable":
      return { symbol: "carrot", bg: "rgba(79, 138, 91, 0.15)", fg: "#417A4C" };
    case "mushroom":
      return { symbol: "leaf", bg: "rgba(140, 111, 76, 0.16)", fg: "#7D6140" };
    case "fruit":
      return { symbol: "apple", bg: "rgba(198, 99, 108, 0.15)", fg: "#A64B54" };
    case "eggDairy":
      return { symbol: "egg", bg: "rgba(217, 159, 60, 0.16)", fg: "#B57B1C" };
    case "tofu":
      return { symbol: "salad", bg: "rgba(158, 123, 86, 0.15)", fg: "#8A6945" };
    case "grain":
      return { symbol: "grain", bg: "rgba(182, 138, 67, 0.16)", fg: "#966E2E" };
    case "condiment":
    case "oil":
    case "pickle":
      return { symbol: "drop", bg: "rgba(166, 99, 75, 0.15)", fg: "#96543D" };
    case "instantMeal":
    case "frozenFood":
      return { symbol: "soup", bg: "rgba(92, 111, 168, 0.15)", fg: "#4E6199" };
    case "dryNut":
      return { symbol: "nut", bg: "rgba(138, 104, 70, 0.16)", fg: "#7A5B3B" };
    case "beverage":
      return { symbol: "cup.and.saucer", bg: "rgba(78, 110, 129, 0.15)", fg: "#466578" };
    case "leftover":
      return { symbol: "cookie", bg: "rgba(111, 95, 125, 0.15)", fg: "#635370" };
    default:
      return { symbol: "fork.knife", bg: "var(--app-accent-soft)", fg: "var(--app-accent)" };
  }
}

export function iconForInventoryItem(item: Pick<InventoryItem, "foodGroupRaw" | "name">) {
  return iconForFoodGroup(item.foodGroupRaw, item.name);
}
