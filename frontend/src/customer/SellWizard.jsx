import React, { useState, useEffect } from 'react';
import { createPortal } from 'react-dom';
import {
  Smartphone, Tablet, Laptop, Watch, AlertOctagon, Layers,
  Search, ArrowRight, ArrowLeft, Check, CheckCircle2, ChevronRight,
  Sparkles, ShieldCheck, MapPin, Calendar, Clock, CreditCard, Banknote,
  HelpCircle, AlertTriangle, Copy, Truck, Gift, FileText, X
} from 'lucide-react';
import { api, getCachedPublicSync } from '../services/api';
import { formatImageSrc } from '../utils/imageCompressor';

function ResponsiveModal({ isOpen, onClose, title, children }) {
  if (!isOpen) return null;
  return createPortal(
    <div className="fixed inset-0 z-[9999] flex items-end sm:items-center justify-center p-0 sm:p-4 bg-slate-900/60 backdrop-blur-sm animate-fade-in">
      <div
        className="w-full sm:max-w-md bg-white rounded-t-3xl sm:rounded-2xl shadow-2xl border border-slate-200 flex flex-col max-h-[90vh] sm:max-h-[85vh] overflow-hidden"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="p-4 sm:p-5 border-b border-slate-100 flex items-center justify-between shrink-0 bg-slate-50/50">
          <h3 className="font-extrabold text-base text-slate-900">{title}</h3>
          <button
            type="button"
            onClick={onClose}
            className="p-1.5 rounded-full hover:bg-slate-200 text-slate-400 hover:text-slate-700 transition"
          >
            <X className="w-5 h-5" />
          </button>
        </div>
        <div className="p-4 sm:p-6 overflow-y-auto flex-1">
          {children}
        </div>
      </div>
    </div>,
    document.body
  );
}

export default function SellWizard({ onOrderCreated, currentUser, onOpenAuth }) {
  // Navigation: 1=Category, 2=Brand, 3=Model&Variant, 3.5=TriageHealthCheck, 4=Questionnaire(Steps 2-10), 5=Quote, 6=PickupBooking, 7=Success
  const [currentScreen, setCurrentScreen] = useState(1);
  const [questionStepIndex, setQuestionStepIndex] = useState(0);

  // Smoothly scroll to top on every step/screen transition until order completion
  useEffect(() => {
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }, [currentScreen, questionStepIndex]);

  // Triage Health Check Questions (Dynamic DB-driven)
  const [triageQuestions, setTriageQuestions] = useState([]);
  const [triageAnswers, setTriageAnswers] = useState({}); // code -> 'YES' | 'NO'
  const [triageLoading, setTriageLoading] = useState(false);

  // Dynamic DB Lists
  const [categories, setCategories] = useState([]);
  const [categoriesLoading, setCategoriesLoading] = useState(true);
  const [brands, setBrands] = useState([]);
  const [brandsLoading, setBrandsLoading] = useState(true);
  const [seriesList, setSeriesList] = useState([]);
  const [models, setModels] = useState([]);
  const [rawQuestionSteps, setRawQuestionSteps] = useState([]);
  const [questionSteps, setQuestionSteps] = useState([]);

  // Selections
  const [selectedCategory, setSelectedCategory] = useState(null);
  const [selectedBrand, setSelectedBrand] = useState(null);
  const [selectedSeriesId, setSelectedSeriesId] = useState('ALL');
  const [selectedModel, setSelectedModel] = useState(null);
  const [selectedVariant, setSelectedVariant] = useState(null);
  const [heroSlides, setHeroSlides] = useState([]);
  const [heroLoading, setHeroLoading] = useState(true);
  const [currentSlideIdx, setCurrentSlideIdx] = useState(0);

  // Auto-cycle hero slides every 5 seconds
  useEffect(() => {
    if (heroSlides.length <= 1) return;
    const timer = setInterval(() => {
      setCurrentSlideIdx((prev) => (prev + 1) % heroSlides.length);
    }, 5000);
    return () => clearInterval(timer);
  }, [heroSlides.length]);
  const [selectedOptionCodes, setSelectedOptionCodes] = useState([]);
  const [stepCustomNotes, setStepCustomNotes] = useState({});
  const [isCustomDevice, setIsCustomDevice] = useState(false);
  const [customDeviceName, setCustomDeviceName] = useState('');
  const [customDeviceCategory, setCustomDeviceCategory] = useState('Others');
  const [customDeviceSpecs, setCustomDeviceSpecs] = useState('128GB');
  const [customExpectedPrice, setCustomExpectedPrice] = useState('8000');

  // Filters
  const [brandSearch, setBrandSearch] = useState('');
  const [modelSearch, setModelSearch] = useState('');
  const [visibleModelCount, setVisibleModelCount] = useState(12);
  const [brandModelsLoading, setBrandModelsLoading] = useState(false);

  useEffect(() => {
    setVisibleModelCount(12);
  }, [modelSearch, selectedSeriesId]);

  // Safeguard: auto-fetch questionnaire steps if empty when entering questionnaire
  useEffect(() => {
    if (currentScreen === 4 && questionSteps.length === 0) {
      api.getConditionCategories(false, selectedBrand?.id || '').then((qSteps) => {
        if (Array.isArray(qSteps) && qSteps.length > 0) {
          const clean = deduplicateSteps(qSteps);
          setRawQuestionSteps(clean);
          setQuestionSteps(buildFilteredQuestionSteps(clean, selectedModel, triageQuestions, triageAnswers));
        }
      }).catch(console.error);
    }
  }, [currentScreen, questionSteps.length, selectedBrand]);

  // Auto-default flawless/expected option for SINGLE-selection steps (e.g. Age of mobile, Screen condition)
  useEffect(() => {
    if (currentScreen === 4 && questionSteps.length > 0) {
      const cat = questionSteps[questionStepIndex];
      if (cat && cat.selection_type === 'SINGLE' && Array.isArray(cat.options) && cat.options.length > 0) {
        const hasSelected = cat.options.some(o => selectedOptionCodes.includes(o.code));
        if (!hasSelected) {
          const defaultOpt =
            cat.options.find(
              o => !o.is_defect && !o.is_accessory_bonus && Number(o.default_deduction_value) === 0
            ) || cat.options.find(o => Number(o.default_deduction_value) === 0) || cat.options[0];
          if (defaultOpt) {
            setSelectedOptionCodes(prev => [...prev.filter(c => !cat.options.some(o => o.code === c)), defaultOpt.code]);
          }
        }
      }
    }
  }, [currentScreen, questionStepIndex, questionSteps, triageAnswers, selectedOptionCodes]);

// Valuation Quote
const [valuationResult, setValuationResult] = useState(null);
const [valuing, setValuing] = useState(false);

// Customer Contact & Pickup Form
// Pickup Cutoff Rule:
// Same-day is strictly prohibited.
// After 8:00 PM IST (20:00), earliest pickup is Day After Tomorrow (+2 days).
// Before 8:00 PM IST, earliest pickup is Tomorrow (+1 day).
const getEarliestPickupDateStr = () => {
  const now = new Date();
  const istOffset = 5.5 * 60 * 60 * 1000;
  const istDate = new Date(now.getTime() + (now.getTimezoneOffset() * 60000) + istOffset);
  const isLate = istDate.getHours() >= 20;
  istDate.setDate(istDate.getDate() + (isLate ? 2 : 1));
  return istDate.toISOString().split('T')[0];
};

const isAfter8PMCutoff = () => {
  const now = new Date();
  const istOffset = 5.5 * 60 * 60 * 1000;
  const istDate = new Date(now.getTime() + (now.getTimezoneOffset() * 60000) + istOffset);
  return istDate.getHours() >= 20;
};

const [customerName, setCustomerName] = useState(currentUser?.full_name || '');
const [customerPhone, setCustomerPhone] = useState(currentUser?.phone || '');
const [alternatePhone, setAlternatePhone] = useState('');
const [customerEmail, setCustomerEmail] = useState(currentUser?.email || '');
const [pickupAddress, setPickupAddress] = useState(currentUser?.default_address || '');
const [pickupCity, setPickupCity] = useState(currentUser?.city || '');
const [upiInputMode, setUpiInputMode] = useState(
  (currentUser?.default_upi_id || '').includes('@') ? 'ID' : 'NUMBER'
); // 'NUMBER' | 'ID'
const [pickupPincode, setPickupPincode] = useState(currentUser?.pincode || '');
const [pickupDate, setPickupDate] = useState(getEarliestPickupDateStr());
const [pickupSlot, setPickupSlot] = useState('Afternoon (1:00 PM - 5:00 PM)');

// Live Location & Pincode Lookup States
const [detectingLocation, setDetectingLocation] = useState(false);
const [pincodeLoading, setPincodeLoading] = useState(false);
const [pincodeInfo, setPincodeInfo] = useState(null);

const handleDetectLocation = () => {
  if (!navigator.geolocation) {
    alert('Geolocation is not supported by your browser.');
    return;
  }
  setDetectingLocation(true);
  navigator.geolocation.getCurrentPosition(
    async (pos) => {
      try {
        const { latitude, longitude } = pos.coords;
        const res = await fetch(`https://nominatim.openstreetmap.org/reverse?format=json&lat=${latitude}&lon=${longitude}`);
        if (res.ok) {
          const data = await res.json();
          const addr = data.address || {};
          const city = addr.city || addr.town || addr.municipality || addr.state_district || addr.suburb || 'City';
          const postcode = addr.postcode ? addr.postcode.replace(/\D/g, '').slice(0, 6) : '';
          const roadParts = [addr.house_number, addr.road, addr.neighbourhood, addr.suburb].filter(Boolean);
          const fullStreet = roadParts.length > 0 ? roadParts.join(', ') : (data.display_name?.split(',').slice(0, 3).join(',') || '');

          if (fullStreet) setPickupAddress(fullStreet);
          if (city) setPickupCity(city);
          if (postcode && postcode.length === 6) {
            setPickupPincode(postcode);
            verifyPincode(postcode);
          }
        }
      } catch (err) {
        console.warn('Reverse geocode failed:', err);
      } finally {
        setDetectingLocation(false);
      }
    },
    () => {
      setDetectingLocation(false);
      alert('Could not detect location. Please enter address manually.');
    },
    { timeout: 10000, enableHighAccuracy: true }
  );
};

const verifyPincode = async (pin) => {
  const clean = String(pin || '').trim().replace(/\D/g, '');
  if (clean.length !== 6) {
    setPincodeInfo(null);
    return;
  }
  setPincodeLoading(true);
  try {
    const res = await api.lookupPincode(clean);
    if (res && res.valid) {
      setPincodeInfo(res);
      if (res.city) {
        setPickupCity(res.city);
      }
    } else {
      setPincodeInfo({ valid: false, message: 'Invalid PIN code' });
    }
  } catch {
    setPincodeInfo(null);
  } finally {
    setPincodeLoading(false);
  }
};

// Payout Method
const [beneficiaryType, setBeneficiaryType] = useState('UPI');
const [beneficiaryName, setBeneficiaryName] = useState(currentUser?.full_name || '');
const [beneficiaryUpiId, setBeneficiaryUpiId] = useState(currentUser?.default_upi_id || '');
const [beneficiaryAccountNo, setBeneficiaryAccountNo] = useState('');
const [beneficiaryIfsc, setBeneficiaryIfsc] = useState('');

const [submitting, setSubmitting] = useState(false);
const [createdOrder, setCreatedOrder] = useState(null);
const [copiedCode, setCopiedCode] = useState(false);

// Modal & Address Toggle States
const [isEditingAddress, setIsEditingAddress] = useState(false);
const [summaryModalOpen, setSummaryModalOpen] = useState(false);

// Helper: Deduplicate condition categories/steps by trimmed name
const deduplicateSteps = (steps) => {
  if (!Array.isArray(steps)) return [];
  const seen = new Set();
  const result = [];
  for (const s of steps) {
    const key = (s.name || '').trim().toLowerCase();
    if (!key) continue;
    if (!seen.has(key)) {
      seen.add(key);
      result.push(s);
    }
  }
  return result;
};

const isWarrantyCategory = (cat) => {
  const n = String(cat?.name || '').toLowerCase();
  return n.includes('warranty') || n.includes('age of') || (cat?.options || []).some(o => o?.is_warranty);
};

const isWarrantyAllowed = (modelObj, tqs, answers) => {
  const safeTqs = Array.isArray(tqs) ? tqs : [];
  const hasAnyNo = safeTqs.some(q => String(answers?.[q?.code] || '').toUpperCase() === 'NO');
  if (hasAnyNo) return false;
  const warrantyQs = safeTqs.filter(q => String(q?.code || '').toUpperCase().includes('WARRANTY'));
  return warrantyQs.length === 0 || warrantyQs.some(q => String(answers?.[q.code] || '').toUpperCase() === 'YES');
};

const _isItemVisibleWeb = (item, answers, selectedCodes) => {
  if (!item || typeof item !== 'object') return true;
  const reqTriage = item.show_if_triage;
  if (reqTriage && typeof reqTriage === 'object' && !Array.isArray(reqTriage)) {
    for (const [tqCode, expected] of Object.entries(reqTriage)) {
      if (!expected) continue;
      if (String(answers?.[tqCode] || '').trim().toUpperCase() !== String(expected).trim().toUpperCase()) {
        return false;
      }
    }
  }
  const hideList = Array.isArray(item.hide_if_codes) ? item.hide_if_codes : [];
  if (hideList.length > 0 && Array.isArray(selectedCodes)) {
    const selectedSet = new Set(selectedCodes);
    if (hideList.some(c => selectedSet.has(c))) {
      return false;
    }
  }
  return true;
};

const buildFilteredQuestionSteps = (sourceSteps, modelObj, tqs, answers, selectedCodes = []) => {
  const safe = Array.isArray(sourceSteps) ? sourceSteps : [];
  const allowWarranty = isWarrantyAllowed(modelObj, tqs, answers);

  const visibleSteps = safe
    .filter(cat => _isItemVisibleWeb(cat, answers, selectedCodes))
    .filter(cat => allowWarranty || !isWarrantyCategory(cat))
    .map(cat => ({
      ...cat,
      options: (cat?.options || [])
        .filter(o => allowWarranty || !o?.is_warranty)
        .filter(o => _isItemVisibleWeb(o, answers, selectedCodes)),
    }))
    .filter(cat => (cat?.options || []).length > 0);

  if (!allowWarranty) {
    return visibleSteps;
  }
  const nonWarranty = visibleSteps.filter(cat => !isWarrantyCategory(cat));
  const warranty = visibleSteps.filter(cat => isWarrantyCategory(cat));
  return [...nonWarranty, ...warranty];
};

// Helper: Get upcoming 7 pickup date slots
const getUpcomingDates = () => {
  const list = [];
  const now = new Date();
  const istOffset = 5.5 * 60 * 60 * 1000;
  const istDate = new Date(now.getTime() + (now.getTimezoneOffset() * 60000) + istOffset);
  const isLate = istDate.getHours() >= 20;
  const startOffset = isLate ? 2 : 1;

  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  const days = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];

  for (let i = 0; i < 7; i++) {
    const d = new Date(now.getTime() + (now.getTimezoneOffset() * 60000) + istOffset);
    d.setDate(d.getDate() + startOffset + i);
    const isoStr = d.toISOString().split('T')[0];
    const monthStr = months[d.getMonth()];
    const dayNum = String(d.getDate()).padStart(2, '0');
    const dayOfWeek = days[d.getDay()];
    list.push({
      iso: isoStr,
      month: monthStr,
      dayNum: dayNum,
      dayOfWeek: dayOfWeek,
      formatted: `${monthStr} ${dayNum} ${dayOfWeek}`
    });
  }
  return list;
};

// Initial Load: Categories, Brands & CMS in ONE Parallel Batch (0ms on repeat via SWR)
useEffect(() => {
  loadInitialData();
}, []);

useEffect(() => {
  if (currentUser) {
    if (!customerName) setCustomerName(currentUser.full_name || '');
    if (!customerPhone) setCustomerPhone(currentUser.phone || '');
    if (!customerEmail) setCustomerEmail(currentUser.email || '');
    if (!pickupAddress) setPickupAddress(currentUser.default_address || '');
    if (!pickupCity) setPickupCity(currentUser.city || '');
    if (!pickupPincode && currentUser.pincode) {
      setPickupPincode(currentUser.pincode);
      verifyPincode(currentUser.pincode);
    }
    if (!beneficiaryName) setBeneficiaryName(currentUser.full_name || '');
    if (!beneficiaryUpiId) {
      if (currentUser.default_upi_id) {
        setBeneficiaryUpiId(currentUser.default_upi_id);
        setUpiInputMode(currentUser.default_upi_id.includes('@') ? 'ID' : 'NUMBER');
      } else {
        const regDigits = String(currentUser.phone || customerPhone || '').replace(/\D/g, '');
        if (regDigits.length >= 10) {
          setBeneficiaryUpiId(regDigits.slice(-10));
          setUpiInputMode('NUMBER');
        }
      }
    }
  }
}, [currentUser]);

const sortBrands = (list) =>
  [...(Array.isArray(list) ? list : [])].sort((a, b) => {
    const orderDiff = (a?.display_order ?? 0) - (b?.display_order ?? 0);
    if (orderDiff !== 0) return orderDiff;
    return (a?.name || '').localeCompare(b?.name || '');
  });

const applyCmsHeroSlides = (cmsData) => {
  const sections = Array.isArray(cmsData) ? cmsData : (Array.isArray(cmsData?.results) ? cmsData.results : []);
  const heroSec =
    sections.find((s) => (s.section_type || '').toUpperCase() === 'HERO_CAROUSEL') ||
    sections.find((s) => Array.isArray(s.data_json?.slides));
  if (heroSec && Array.isArray(heroSec.data_json?.slides)) {
    const activeSlides = heroSec.data_json.slides.filter(
      (s) => s && s.is_active !== false && (s.image_base64 || s.type !== 'IMAGE')
    );
    setHeroSlides(activeSlides);
    setCurrentSlideIdx(0);
  } else {
    setHeroSlides([]);
  }
  setHeroLoading(false);
};

const loadInitialData = async () => {
  // 1. Hydrate immediately from bounded public cache if available (returning visitors see content without waiting)
  const cachedCats = getCachedPublicSync('/catalog/categories/?all=false');
  const cachedBrands = getCachedPublicSync('/catalog/brands/?include_models=false&all=false');
  const cachedCms = getCachedPublicSync('/catalog/cms/sections/');

  let defaultCategoryId = null;
  if (Array.isArray(cachedCats) && cachedCats.length > 0) {
    setCategories(cachedCats);
    setCategoriesLoading(false);
    defaultCategoryId = cachedCats[0].id;
    setSelectedCategory(cachedCats[0]);
  } else {
    setCategoriesLoading(true);
  }

  if (Array.isArray(cachedBrands) && cachedBrands.length > 0) {
    const scoped = defaultCategoryId
      ? cachedBrands.filter((b) => !b.category || b.category === defaultCategoryId)
      : cachedBrands;
    setBrands(sortBrands(scoped.length > 0 ? scoped : cachedBrands));
    setBrandsLoading(false);
  } else {
    setBrandsLoading(true);
  }

  if (cachedCms) {
    applyCmsHeroSlides(cachedCms);
  }

  // 2. Fetch Categories, Initial Brands, and Hero CMS independently (never block fast sections behind heavy CMS slides)
  let latestCats = Array.isArray(cachedCats) ? cachedCats : [];
  let latestBrands = Array.isArray(cachedBrands) ? cachedBrands : [];

  const applyBrandsForDefaultCategory = (catsList, brandsList) => {
    if (!Array.isArray(brandsList) || brandsList.length === 0) return;
    const catId = catsList.length > 0 ? catsList[0].id : null;
    const scoped = catId ? brandsList.filter((b) => !b.category || b.category === catId) : brandsList;
    setBrands(sortBrands(scoped.length > 0 ? scoped : brandsList));
  };

  api.getCategories()
    .then((cats) => {
      latestCats = Array.isArray(cats) ? cats : [];
      setCategories(latestCats);
      setCategoriesLoading(false);
      if (latestCats.length > 0) {
        setSelectedCategory((prev) => prev || latestCats[0]);
      }
      applyBrandsForDefaultCategory(latestCats, latestBrands);
    })
    .catch(() => {
      setCategoriesLoading(false);
    });

  api.getBrands(false, false)
    .then((initialBrands) => {
      latestBrands = Array.isArray(initialBrands) ? initialBrands : [];
      applyBrandsForDefaultCategory(latestCats, latestBrands);
      setBrandsLoading(false);
    })
    .catch(() => {
      setBrandsLoading(false);
    });

  api.getCMSSections()
    .then((cmsData) => {
      applyCmsHeroSlides(cmsData);
    })
    .catch(() => {
      setHeroLoading(false);
    });

  // 3. Pre-fetch condition categories questionnaire in background so it never blocks front page paint
  api.getConditionCategories().then((qSteps) => {
    const clean = deduplicateSteps(qSteps);
    setRawQuestionSteps(clean);
    setQuestionSteps(clean);
  }).catch(() => { });
};

const handleSelectCategory = async (category) => {
  setSelectedCategory(category);
  setSelectedBrand(null);
  setSelectedModel(null);
  setSelectedVariant(null);
  setBrandsLoading(true);
  try {
    const brandsData = await api.getBrands(false, false, category.id);
    setBrands(sortBrands(brandsData));
  } catch (e) {
    console.error(e);
  } finally {
    setBrandsLoading(false);
  }
};

const handleSelectBrand = async (brand) => {
  setSelectedBrand(brand);
  setSelectedModel(null);
  setSelectedVariant(null);
  setSelectedSeriesId('ALL');
  setModelSearch('');
  setVisibleModelCount(12);
  setBrandModelsLoading(true);
  try {
    const [modelsData, seriesData, brandSteps] = await Promise.all([
      api.getModels(brand.id),
      api.getSeries(brand.id),
      api.getConditionCategories(false, brand.id).catch(() => []),
    ]);
    const safeModels = Array.isArray(modelsData) ? modelsData : (modelsData?.results || []);
    setModels(safeModels);
    setSeriesList(Array.isArray(seriesData) ? seriesData : []);
    if (brandSteps && brandSteps.length > 0) {
      const cleanBrandSteps = deduplicateSteps(brandSteps);
      setRawQuestionSteps(cleanBrandSteps);
      setQuestionSteps(cleanBrandSteps);
    }
    setCurrentScreen(3);
  } catch (e) {
    console.error(e);
  } finally {
    setBrandModelsLoading(false);
  }
};

const handleSelectModel = (model) => {
  setSelectedModel(model);
  if (model.variants && model.variants.length > 0) {
    setSelectedVariant(model.variants[0]);
  } else {
    setSelectedVariant(null);
  }
  setTimeout(() => {
    document.getElementById('sell-variant-panel')?.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
  }, 60);
};

const toggleOptionCode = (code, exclusiveGroup) => {
  setSelectedOptionCodes((prev) => {
    let next = [...prev];
    const currentCat = questionSteps[questionStepIndex];
    const selType = String(currentCat?.selection_type || 'SINGLE').toUpperCase();
    const isMultiple = selType === 'MULTIPLE' || selType === 'ACCESSORY';

    if (!isMultiple) {
      // Single selection / radio step: replace any other selection in this step
      const catCodes = new Set((currentCat?.options || []).map((o) => o.code));
      return [...next.filter((c) => !catCodes.has(c)), code];
    }

    if (next.includes(code)) {
      return next.filter((c) => c !== code);
    }
    if (currentCat) {
      const opts = currentCat.options || [];
      const clickedOpt = opts.find((o) => o.code === code);
      const catCodes = new Set(opts.map((o) => o.code));

      // Enforce DB exclusive_group mutual exclusion if set
      if (exclusiveGroup) {
        const sameGroupCodes = new Set(opts.filter((o) => o.exclusive_group === exclusiveGroup).map((o) => o.code));
        next = next.filter((c) => !sameGroupCodes.has(c));
      }

      // DB-driven mutual exclusion between zero-deduction non-defect options and defect options
      const isCleanOption = (o) =>
        o && !o.is_defect && !o.is_accessory_bonus && !o.is_warranty && Number(o.default_deduction_value) === 0;
      if (isCleanOption(clickedOpt)) {
        next = next.filter((c) => !catCodes.has(c));
      } else if (clickedOpt && clickedOpt.is_defect) {
        const cleanCodes = new Set(opts.filter(isCleanOption).map((o) => o.code));
        next = next.filter((c) => !cleanCodes.has(c));
      }
    }
    next.push(code);
    const sourceSteps = rawQuestionSteps.length > 0 ? rawQuestionSteps : questionSteps;
    const nextSteps = buildFilteredQuestionSteps(sourceSteps, selectedModel, triageQuestions, triageAnswers, next);
    setQuestionSteps(nextSteps);
    const visibleOptCodes = new Set(nextSteps.flatMap(s => (s.options || []).map(o => o.code)));
    return next.filter(c => visibleOptCodes.has(c));
  });
};

const computeValuation = async (overrideTriageAnswers = null) => {
  if (!selectedVariant) return;
  setValuing(true);
  try {
    const answersToUse = overrideTriageAnswers || triageAnswers;
    const res = await api.calculateEstimate(selectedVariant.id, selectedOptionCodes, answersToUse);
    setValuationResult(res);
    setCurrentScreen(5); // Show quote screen
  } catch (e) {
    alert("Valuation calculation failed: " + e.message);
  } finally {
    setValuing(false);
  }
};

const handleTriageAnswer = (code, val) => {
  setTriageAnswers(prev => {
    const updated = { ...prev, [code]: val };
    // If answered NO, find disabled questions and clear them
    const qObj = triageQuestions.find(q => q.code === code);
    if (val === 'NO') {
      if (qObj && Array.isArray(qObj.disables_question_codes)) {
        for (const dc of qObj.disables_question_codes) {
          delete updated[dc];
        }
      }
      // If any non-warranty earlier question is NO, device is ineligible for warranty — clear any warranty answer
      if (!String(code || '').toUpperCase().includes('WARRANTY')) {
        for (const q of triageQuestions) {
          if (String(q?.code || '').toUpperCase().includes('WARRANTY')) {
            delete updated[q.code];
          }
        }
      }
    }
    return updated;
  });
};

// Compute disabled triage question codes based on current answers
const getDisabledTriageCodes = () => {
  const disabled = new Set();
  let anyNonWarrantyNo = false;
  for (const q of triageQuestions) {
    if (triageAnswers[q.code] === 'NO') {
      if (!String(q?.code || '').toUpperCase().includes('WARRANTY')) {
        anyNonWarrantyNo = true;
      }
      if (Array.isArray(q.disables_question_codes)) {
        for (const dc of q.disables_question_codes) {
          disabled.add(dc);
        }
      }
    }
  }
  if (anyNonWarrantyNo) {
    for (const q of triageQuestions) {
      if (String(q?.code || '').toUpperCase().includes('WARRANTY')) {
        disabled.add(q.code);
      }
    }
  }
  return disabled;
};

const getVisibleTriageQuestions = () => {
  const disabled = getDisabledTriageCodes();
  const enabled = triageQuestions.filter(q => !disabled.has(q.code));
  const visible = [];
  for (let i = 0; i < enabled.length; i++) {
    if (i === 0 || triageAnswers[enabled[i - 1].code]) {
      visible.push(enabled[i]);
    } else {
      break;
    }
  }
  return visible;
};

const canProceedTriage = () => {
  const visible = getVisibleTriageQuestions();
  return visible.length > 0 && visible.every(q => Boolean(triageAnswers[q.code]));
};

const handleSubmitBooking = async (e) => {
  if (e && e.preventDefault) e.preventDefault();
  if (!selectedVariant) return;

  if (!currentUser) {
    if (onOpenAuth) onOpenAuth();
    return;
  }

  const addr = pickupAddress || currentUser.default_address;
  if (!addr || !addr.trim()) {
    setIsEditingAddress(true);
    alert("Please provide your doorstep pickup address.");
    return;
  }

  const cleanPin = String(pickupPincode || currentUser.pincode || '').replace(/\D/g, '');
  if (cleanPin.length !== 6) {
    setIsEditingAddress(true);
    alert("Please enter a valid 6-digit doorstep pincode.");
    return;
  }

  let currentPinInfo = pincodeInfo;
  if (!currentPinInfo || currentPinInfo.pincode !== cleanPin) {
    try {
      currentPinInfo = await api.lookupPincode(cleanPin);
      setPincodeInfo(currentPinInfo);
    } catch { }
  }

  if (currentPinInfo && (currentPinInfo.valid === false || currentPinInfo.serviceable === false)) {
    setIsEditingAddress(true);
    alert(currentPinInfo.message || `Not deliverable: Doorstep pickup is not available for pincode ${cleanPin}.`);
    return;
  }

  const cleanCityVal = String(pickupCity || currentUser.city || '').trim();
  if (cleanCityVal && !/^[A-Za-z\s.-]+$/.test(cleanCityVal)) {
    setIsEditingAddress(true);
    alert("City must contain only letters and spaces (no numbers).");
    return;
  }

  if (beneficiaryType === 'UPI') {
    const upiVal = String(beneficiaryUpiId || currentUser.default_upi_id || '').trim();
    if (upiInputMode === 'NUMBER') {
      const digits = upiVal.replace(/\D/g, '');
      if (digits.length !== 10) {
        alert("Please enter a valid 10-digit UPI mobile number.");
        return;
      }
    } else if (!upiVal) {
      alert("Please enter your UPI ID.");
      return;
    }
  }

  setSubmitting(true);
  try {
    const combinedNotes = Object.entries(stepCustomNotes)
      .filter(([_, v]) => v && v.trim())
      .map(([k, v]) => `${k}: "${v.trim()}"`)
      .join('\n');

    const payload = {
      variant_id: selectedVariant ? selectedVariant.id : null,
      is_custom_device: isCustomDevice,
      custom_device_name: customDeviceName || (selectedModel ? selectedModel.name : 'Custom Device'),
      custom_device_category: customDeviceCategory || (selectedCategory ? selectedCategory.name : 'Others'),
      custom_device_specs: customDeviceSpecs || (selectedVariant ? selectedVariant.storage : 'Standard'),
      custom_expected_price: isCustomDevice ? (Number(customExpectedPrice) || 8000) : null,
      other_defects_notes: combinedNotes,
      custom_step_notes: stepCustomNotes,
      selected_option_codes: selectedOptionCodes,
      triage_answers: triageAnswers,
      customer_name: customerName || currentUser.full_name || 'Customer',
      customer_phone: customerPhone || currentUser.phone || '',
      alternate_phone: alternatePhone.trim(),
      customer_email: customerEmail || currentUser.email || '',
      pickup_address: addr.trim(),
      pickup_city: (pickupCity || currentUser.city || 'Doorstep Pickup').trim(),
      pickup_pincode: (pickupPincode || currentUser.pincode || '').trim(),
      pickup_date: pickupDate,
      pickup_slot: pickupSlot,
      beneficiary_type: beneficiaryType,
      beneficiary_name: beneficiaryName || customerName || currentUser.full_name || '',
      beneficiary_upi_id: beneficiaryUpiId || currentUser.default_upi_id || '',
      beneficiary_account_no: beneficiaryAccountNo,
      beneficiary_ifsc: beneficiaryIfsc,
    };
    const res = await api.submitSale(payload);
    if (payload.customer_phone) {
      try { localStorage.setItem('recell_customer_phone', payload.customer_phone); } catch (_) { }
    }
    setCreatedOrder(res);
    setCurrentScreen(7); // Show tracking screen
    if (onOrderCreated) onOrderCreated(res);
  } catch (err) {
    alert("Failed to submit pickup request: " + err.message);
  } finally {
    setSubmitting(false);
  }
};

const filteredBrands = brands.filter(b =>
  b.name.toLowerCase().includes(brandSearch.toLowerCase())
);

const filteredModels = models.filter(m => {
  const matchesSearch = m.name.toLowerCase().includes(modelSearch.toLowerCase());
  const matchesSeries = selectedSeriesId === 'ALL' || String(m.series) === String(selectedSeriesId);
  return matchesSearch && matchesSeries;
});

return (
  <div className="max-w-6xl mx-auto px-3 sm:px-6 py-2 sm:py-5 space-y-5">

    {/* ================= 1. PROMINENT HERO SECTION BANNER ================= */}
    {currentScreen <= 2 && heroLoading && (
      <div className="h-40 sm:h-52 w-full rounded-3xl animate-pulse bg-gradient-to-r from-slate-200/70 via-slate-100 to-slate-200/70 border border-slate-200/80 shadow-sm" />
    )}
    {currentScreen <= 2 && !heroLoading && (() => {
      const slide = heroSlides[currentSlideIdx] || heroSlides[0] || {
        type: 'TEXT',
        badge: 'ZUNO · BuyBack',
        title: 'Sell Your Old Device',
        subtitle: 'Get the best value for your phone, tablet, laptop & more with instant doorstep payout.',
      };
      return (
        <div className="relative overflow-hidden rounded-3xl shadow-xl transition-all duration-500 group border border-emerald-400/30 bg-gradient-to-r from-[#F0FDF4] via-white to-[#DCFCE7]">
          {slide.type === 'IMAGE' && slide.image_base64 ? (
            <div className="relative w-full overflow-hidden rounded-3xl flex items-center justify-center">
              <img
                src={formatImageSrc(slide.image_base64)}
                alt={slide.title || 'Promotional Banner'}
                decoding="async"
                fetchPriority="high"
                className="w-full h-auto object-contain block transition-opacity duration-500 rounded-3xl"
              />
              {slide.title && (
                <div className="hidden sm:block absolute bottom-4 left-4 sm:bottom-6 sm:left-6 bg-black/60 backdrop-blur-md text-white text-xs sm:text-sm font-black px-4 py-2 rounded-2xl border border-white/20">
                  {slide.title}
                </div>
              )}
            </div>
          ) : (
            <div className="bg-gradient-to-r from-[#111315] via-[#111315] to-[#65A30D] text-white p-6 sm:p-8 rounded-3xl shadow-xl flex flex-col md:flex-row items-center justify-between gap-6 border border-emerald-400/30">
              <div className="space-y-2 max-w-xl">
                <span className="text-[10px] font-black uppercase tracking-wider bg-white/20 text-white px-3 py-1 rounded-full">
                  {slide.badge || 'ZUNO · BuyBack'}
                </span>
                <h2 className="text-2xl sm:text-4xl font-black mt-2 leading-tight">
                  {slide.title || 'Sell Your Old Device'}
                </h2>
                <p className="text-xs sm:text-sm text-[#F2FCE2] leading-relaxed">
                  {slide.subtitle || 'Get the best value for your phone, tablet, laptop & more with instant doorstep payout.'}
                </p>
                <div className="pt-2 flex items-center gap-3">
                  <button
                    type="button"
                    onClick={() => {
                      if (categories.length > 0) {
                        handleSelectCategory(categories[0]);
                        setCurrentScreen(2);
                      }
                    }}
                    className="bg-white text-[#111315] font-black text-xs px-5 py-2.5 rounded-xl shadow-lg hover:bg-[#F2FCE2] transition flex items-center gap-1.5"
                  >
                    <span>{slide.cta_text || 'Start Selling Now'}</span>
                    <ArrowRight className="w-3.5 h-3.5" />
                  </button>
                </div>
              </div>

              <div className="w-32 h-32 rounded-2xl bg-white/10 backdrop-blur border border-white/20 flex flex-col items-center justify-center p-3 text-center text-xs shrink-0">
                <Smartphone className="w-10 h-10 text-white mb-2" />
                <span className="font-extrabold text-[11px]">Instant Payout</span>
                <span className="text-[9px] text-emerald-200">Doorstep Verification</span>
              </div>
            </div>
          )}

          {/* Dot Indicators */}
          {heroSlides.length > 1 && (
            <div className="absolute bottom-3 right-4 flex items-center gap-1.5 bg-black/40 backdrop-blur-md px-2.5 py-1 rounded-full z-10">
              {heroSlides.map((_, i) => (
                <button
                  key={i}
                  type="button"
                  onClick={() => setCurrentSlideIdx(i)}
                  className={`h-2 rounded-full transition-all ${i === currentSlideIdx ? 'w-5 bg-white' : 'w-2 bg-white/50'
                    }`}
                />
              ))}
            </div>
          )}
        </div>
      );
    })()}

    {/* ================= 2. CATEGORY PILLS BAR (Mobile-App Matched Design) ================= */}
    {categoriesLoading || categories.length === 0 ? (
      <div className="bg-white/80 backdrop-blur-md rounded-2xl p-2.5 flex items-center gap-2.5 overflow-x-auto scrollbar-none border border-slate-200/80 shadow-sm animate-pulse">
        {[1, 2, 3, 4, 5].map((i) => (
          <div key={i} className="h-11 w-36 bg-slate-200/70 rounded-2xl shrink-0" />
        ))}
      </div>
    ) : (
      <div className="bg-white/85 backdrop-blur-md rounded-2xl p-2 sm:p-2.5 flex items-center gap-2.5 overflow-x-auto scrollbar-none border border-slate-200/80 shadow-sm">
        {categories.map((cat) => {
          const isSelected = selectedCategory?.id === cat.id;
          return (
            <button
              key={cat.id}
              type="button"
              onClick={() => {
                handleSelectCategory(cat);
                setCurrentScreen(2);
              }}
              className={`group px-3.5 sm:px-4 py-2 sm:py-2.5 rounded-2xl text-xs sm:text-sm font-black transition-all duration-200 shrink-0 flex items-center gap-2.5 select-none ${isSelected
                ? 'bg-gradient-to-r from-[#111315] via-[#1a2210] to-[#65A30D] text-white shadow-lg shadow-[#65A30D]/25 border-2 border-[#A3E635] scale-[1.02]'
                : 'bg-white/90 hover:bg-[#F2FCE2]/80 text-[#111315] border border-slate-200/90 hover:border-[#65A30D]/40 shadow-sm hover:shadow hover:-translate-y-0.5'
                }`}
            >
              {/* Circular Icon Badge matching mobile app */}
              <div
                className={`w-7 h-7 sm:w-8 sm:h-8 rounded-xl flex items-center justify-center shrink-0 transition-transform group-hover:scale-105 overflow-hidden ${isSelected
                  ? 'bg-white/20 text-white backdrop-blur-sm border border-white/30'
                  : 'bg-[#F2FCE2] text-[#65A30D] border border-[#65A30D]/20'
                  }`}
              >
                {cat.image_base64 ? (
                  <img src={formatImageSrc(cat.image_base64)} alt={cat.name} loading="lazy" decoding="async" className="w-5 h-5 object-contain" />
                ) : (
                  <span className="text-sm sm:text-base">
                    {cat.name === 'Mobile' ? '📱' : cat.name === 'Tablet' ? '📟' : cat.name === 'Laptop' ? '💻' : cat.name === 'Smartwatch' ? '⌚' : cat.name === 'Dead Phone' ? '⚠️' : '🔌'}
                  </span>
                )}
              </div>

              <div className="flex flex-col text-left">
                <span className="tracking-tight leading-tight">Sell {cat.name}</span>
                {isSelected && (
                  <span className="text-[9px] font-bold text-[#A3E635] tracking-wider uppercase leading-none mt-0.5">
                    Selected
                  </span>
                )}
              </div>

              {isSelected && (
                <span className="w-2 h-2 rounded-full bg-[#A3E635] animate-pulse ml-0.5 shrink-0" />
              )}
            </button>
          );
        })}
      </div>
    )}

    {/* ================= SCREEN 1: CATEGORY SELECTION ================= */}
    {currentScreen === 1 && (
      <div className="space-y-6 animate-fade-in">

        <div className="text-center max-w-xl mx-auto space-y-1">
          <span className="text-[10px] font-black uppercase text-[#65A30D] bg-[#F2FCE2] px-3 py-1 rounded-full border border-[#65A30D]/20">
            Step 1 of Buyback
          </span>
          <h2 className="text-2xl sm:text-3xl font-black text-[#111315]">Sell Your Device</h2>
          <p className="text-xs text-[#64748B]">Choose a device category to get started with instant doorstep valuation</p>
        </div>

        {categoriesLoading || categories.length === 0 ? (
          <div className="py-8 flex flex-col items-center justify-center space-y-6">
            {/* Pulsing ZUNO Logo Loader */}
            <div className="relative flex items-center justify-center">
              <div className="absolute w-24 h-24 rounded-3xl bg-lime-400/20 animate-ping opacity-40 pointer-events-none" />
              <div className="w-20 h-20 rounded-3xl bg-white shadow-xl shadow-lime-500/10 border-2 border-[#65A30D]/30 flex items-center justify-center p-3 relative z-10">
                <img
                  src="/zuno_logo.png"
                  alt="ZUNO"
                  className="w-full h-full object-contain animate-pulse"
                  onError={(e) => {
                    e.currentTarget.style.display = 'none';
                    if (e.currentTarget.nextSibling) e.currentTarget.nextSibling.style.display = 'block';
                  }}
                />
                <span className="hidden font-black text-lime-600 text-lg">ZUNO</span>
              </div>
            </div>

            <div className="text-center space-y-1">
              <p className="text-sm font-black text-slate-800 tracking-wide flex items-center justify-center gap-2">
                <span className="inline-block w-2 h-2 rounded-full bg-[#65A30D] animate-ping" />
                Loading Device Catalogue...
              </p>
              <p className="text-xs text-slate-400">Fetching verified categories and live valuation rates</p>
            </div>

            {/* Shimmer Placeholder Skeleton Grid */}
            <div className="w-full grid grid-cols-2 sm:grid-cols-3 gap-3.5 pt-2">
              {[1, 2, 3, 4, 5, 6].map((idx) => (
                <div
                  key={idx}
                  className="glass-card rounded-3xl p-5 flex flex-col items-center justify-between min-h-[170px] border border-slate-100 bg-white/60 animate-pulse"
                >
                  <div className="w-14 h-14 rounded-2xl bg-slate-200/70" />
                  <div className="w-full space-y-2 flex flex-col items-center my-3">
                    <div className="h-4 bg-slate-200/80 rounded-md w-24" />
                    <div className="h-2.5 bg-slate-100 rounded-md w-32" />
                  </div>
                  <div className="h-3 bg-slate-200/60 rounded-md w-14" />
                </div>
              ))}
            </div>
          </div>
        ) : (
          <div className="grid grid-cols-2 sm:grid-cols-3 gap-3.5 pt-2">
            {categories.map((cat) => (
              <div
                key={cat.id}
                onClick={() => {
                  handleSelectCategory(cat);
                  setCurrentScreen(2);
                }}
                className="relative cursor-pointer rounded-3xl overflow-hidden aspect-[4/3] sm:aspect-[16/11] group border border-slate-200/80 hover:border-[#65A30D]/60 shadow-sm hover:shadow-xl transition-all duration-300 flex items-end bg-white"
              >
                {cat.image_base64 ? (
                  <img
                    src={formatImageSrc(cat.image_base64)}
                    alt={cat.name}
                    loading="lazy"
                    decoding="async"
                    className="absolute inset-0 w-full h-full object-contain object-center p-3 pb-10 group-hover:scale-105 transition-transform duration-300"
                  />
                ) : (
                  <div className="absolute inset-0 flex items-center justify-center text-6xl opacity-90 pb-8 bg-gradient-to-br from-[#111315] via-[#181B1F] to-[#283612]">
                    {cat.name === 'Mobile' ? '📱' : cat.name === 'Tablet' ? '📟' : cat.name === 'Laptop' ? '💻' : cat.name === 'Smartwatch' ? '⌚' : cat.name === 'Dead Phone' ? '⚠️' : '🔌'}
                  </div>
                )}
                <div className="absolute inset-x-0 bottom-0 h-16 bg-gradient-to-t from-black/75 via-black/35 to-transparent" />
                <h4 className="relative z-10 px-4 py-3 font-black text-white text-base sm:text-lg tracking-tight leading-tight drop-shadow">
                  {cat.name}
                </h4>
              </div>
            ))}
          </div>
        )}
      </div>
    )}

    {/* ================= SCREEN 2: CHOOSE BRAND ================= */}
    {currentScreen === 2 && (
      <div className="space-y-4 animate-fade-in">
        <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-3 border-b border-white/80 pb-4">
          <div>
            <div className="flex items-center gap-2">
              <span className="text-[10px] font-black uppercase text-[#65A30D] bg-[#F2FCE2] px-2 py-0.5 rounded-full border border-[#65A30D]/20">
                {selectedCategory?.name || 'Device'}
              </span>
              <h3 className="text-xl sm:text-2xl font-black text-[#111315]">Choose Your Brand</h3>
            </div>
            <p className="text-xs text-[#64748B] mt-0.5">Select the manufacturer brand of your device</p>
          </div>

          <div className="relative w-full sm:w-64">
            <Search className="w-4 h-4 text-[#64748B] absolute left-3 top-1/2 -translate-y-1/2" />
            <input
              type="text"
              placeholder="Search brand..."
              value={brandSearch}
              onChange={(e) => setBrandSearch(e.target.value)}
              className="w-full pl-9 pr-3 py-2 glass-input rounded-xl text-xs font-bold text-[#111315] focus:outline-none"
            />
          </div>
        </div>

        <div className="grid grid-cols-2 sm:grid-cols-4 lg:grid-cols-6 gap-3 pt-2">
          {brandsLoading && brands.length === 0 ? (
            // Fast Shimmer Skeleton Cards during initial cold fetch
            Array.from({ length: 12 }).map((_, i) => (
              <div key={i} className="animate-pulse glass-card rounded-2xl p-4 flex flex-col items-center justify-center min-h-[140px] bg-white/50">
                <div className="w-14 h-10 bg-slate-200/80 rounded-xl mb-3"></div>
                <div className="w-20 h-3.5 bg-slate-200/80 rounded-full"></div>
              </div>
            ))
          ) : (
            filteredBrands.map((brand) => (
              <div
                key={brand.id}
                onClick={() => handleSelectBrand(brand)}
                className="group cursor-pointer glass-card glass-card-hover rounded-2xl p-4 text-center transition flex flex-col items-center justify-center min-h-[140px]"
              >
                <div className="w-full h-14 px-2 flex items-center justify-center mb-2 group-hover:scale-105 transition-transform">
                  {brandModelsLoading && selectedBrand?.id === brand.id ? (
                    <div className="w-7 h-7 border-2 border-[#65A30D] border-t-transparent rounded-full animate-spin" />
                  ) : brand.logo_base64 ? (
                    <img src={formatImageSrc(brand.logo_base64)} alt={brand.name} loading="lazy" decoding="async" className="w-full h-full max-h-11 max-w-[85%] object-contain object-center" />
                  ) : (
                    <Smartphone className="w-8 h-8 text-[#65A30D]" />
                  )}
                </div>
                <h4 className="font-black text-[#111315] text-xs sm:text-sm group-hover:text-[#65A30D] transition">{brand.name}</h4>
              </div>
            ))
          )}
        </div>
      </div>
    )}

    {/* ================= SCREEN 3: CHOOSE MODEL & STORAGE VARIANT ================= */}
    {currentScreen === 3 && (
      <div className="space-y-5 animate-fade-in">
        {/* Header */}
        <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-3 border-b border-white/80 pb-4">
          <div>
            <div className="flex items-center gap-2">
              <button
                onClick={() => setCurrentScreen(2)}
                className="p-1 rounded-lg hover:bg-white/60 text-[#64748B]"
              >
                <ArrowLeft className="w-4 h-4" />
              </button>
              <h3 className="text-xl sm:text-2xl font-black text-[#111315]">
                {selectedBrand?.name} — Choose Model
              </h3>
            </div>
            <p className="text-xs text-[#64748B] mt-0.5">Select your specific model and storage capacity</p>
          </div>

          <div className="relative w-full sm:w-64">
            <Search className="w-4 h-4 text-[#64748B] absolute left-3 top-1/2 -translate-y-1/2" />
            <input
              type="text"
              placeholder="Search device model..."
              value={modelSearch}
              onChange={(e) => setModelSearch(e.target.value)}
              className="w-full pl-9 pr-3 py-2 glass-input rounded-xl text-xs font-bold text-[#111315] focus:outline-none"
            />
          </div>
        </div>

        {/* Series Filter Pills */}
        {seriesList.length > 0 && (
          <div className="flex gap-2 overflow-x-auto pb-1 scrollbar-none">
            <button
              onClick={() => setSelectedSeriesId('ALL')}
              className={`px-3 py-1.5 rounded-xl text-xs font-black transition whitespace-nowrap ${selectedSeriesId === 'ALL'
                ? 'bg-[#65A30D] text-white shadow-sm'
                : 'glass-card text-[#64748B] hover:bg-white'
                }`}
            >
              All Series
            </button>
            {seriesList.map((s) => (
              <button
                key={s.id}
                onClick={() => setSelectedSeriesId(s.id)}
                className={`px-3 py-1.5 rounded-xl text-xs font-black transition whitespace-nowrap ${selectedSeriesId === s.id
                  ? 'bg-[#65A30D] text-white shadow-sm'
                  : 'glass-card text-[#64748B] hover:bg-white'
                  }`}
              >
                {s.name}
              </button>
            ))}
          </div>
        )}

        {/* Models Grid & Storage Variants */}
        <div className="grid grid-cols-1 md:grid-cols-3 gap-5">
          {/* Models Column */}
          <div className="md:col-span-2 space-y-3">
            <div className="grid grid-cols-2 sm:grid-cols-3 gap-3 max-h-[500px] overflow-y-auto pr-1">
              {filteredModels.slice(0, visibleModelCount).map((m) => {
                const isSelected = selectedModel?.id === m.id;
                return (
                  <div
                    key={m.id}
                    onClick={() => handleSelectModel(m)}
                    className={`cursor-pointer rounded-2xl p-3 text-center transition flex flex-col items-center justify-between min-h-[160px] ${isSelected
                      ? 'border-2 border-[#65A30D] bg-[#F2FCE2]/70 shadow-md ring-2 ring-[#65A30D]/20'
                      : 'glass-card glass-card-hover'
                      }`}
                  >
                    <div className="w-full aspect-square max-w-[100px] mx-auto bg-white rounded-xl flex items-center justify-center p-2 overflow-hidden border border-slate-100">
                      {m.image_base64 ? (
                        <img src={formatImageSrc(m.image_base64)} alt={m.name} loading="lazy" decoding="async" className="w-full h-full object-contain object-center" />
                      ) : (
                        <Smartphone className="w-8 h-8 text-[#65A30D]" />
                      )}
                    </div>
                    <div>
                      <h4 className="font-black text-xs text-[#111315] mt-2 line-clamp-2">{m.name}</h4>
                      <span className="text-[10px] text-[#65A30D] font-bold block mt-0.5">
                        {m.variants?.length || 0} Variants
                      </span>
                    </div>
                  </div>
                );
              })}
            </div>

            {filteredModels.length > visibleModelCount && (
              <div className="pt-1 text-center">
                <button
                  type="button"
                  onClick={() => setVisibleModelCount(prev => prev + 12)}
                  className="w-full py-2.5 px-4 bg-white/90 hover:bg-white text-[#65A30D] font-extrabold text-xs rounded-2xl border border-emerald-200 shadow-sm hover:shadow transition flex items-center justify-center gap-2 group"
                >
                  <span>Load More Models ({Math.min(visibleModelCount, filteredModels.length)} of {filteredModels.length})</span>
                  <span className="text-[10px] bg-emerald-100 text-[#65A30D] px-2 py-0.5 rounded-full font-bold group-hover:scale-105 transition-transform">
                    +{Math.min(12, filteredModels.length - visibleModelCount)}
                  </span>
                </button>
              </div>
            )}
          </div>

          {/* Storage Variants Column */}
          <div id="sell-variant-panel" className="glass-panel rounded-3xl p-5 shadow-sm space-y-4">
            <h4 className="font-black text-sm text-[#111315] flex items-center gap-1.5">
              <Layers className="w-4 h-4 text-[#65A30D]" />
              Select Storage Variant:
            </h4>

            {selectedModel ? (
              <div className="space-y-3">
                <div className="space-y-2">
                  {selectedModel.variants?.map((v) => {
                    const isVarSelected = selectedVariant?.id === v.id;
                    return (
                      <div
                        key={v.id}
                        onClick={() => setSelectedVariant(v)}
                        className={`cursor-pointer p-3 rounded-2xl border-2 transition flex items-center justify-between ${isVarSelected
                          ? 'border-[#65A30D] bg-[#65A30D] text-white shadow-md'
                          : 'glass-card text-[#111315] hover:border-[#65A30D]/40'
                          }`}
                      >
                        <div>
                          <p className="font-black text-sm">
                            {v.ram ? `${v.ram} / ` : ''}{v.storage}
                          </p>
                        </div>
                        {isVarSelected && <CheckCircle2 className="w-5 h-5 text-white shrink-0" />}
                      </div>
                    );
                  })}
                </div>

                <div className="mt-4 p-3 rounded-2xl bg-white/80 border border-slate-200/80 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                  {selectedVariant && (
                    <div>
                      <p className="text-[10px] font-bold text-[#64748B] uppercase tracking-wide">
                        Estimated Base Value · {selectedVariant.storage}
                      </p>
                      <p className="text-lg font-black text-[#4D7C0F]">
                        ₹{Number(selectedVariant.base_price).toLocaleString('en-IN')}
                      </p>
                    </div>
                  )}
                  <button
                    onClick={async () => {
                      const sourceSteps = rawQuestionSteps.length > 0 ? rawQuestionSteps : questionSteps;
                      setQuestionSteps(buildFilteredQuestionSteps(sourceSteps, selectedModel, [], {}));
                      setTriageLoading(true);
                      try {
                        const tqs = await api.getTriageQuestions(false, selectedBrand?.id || '');
                        let safeTqs = Array.isArray(tqs) ? tqs : (tqs?.results || []);
                        if (selectedModel?.has_warranty === false) {
                          safeTqs = safeTqs.filter(q => !String(q.code || '').toUpperCase().includes('WARRANTY'));
                        }
                        if (safeTqs.length > 0) {
                          setTriageQuestions(safeTqs);
                          setTriageAnswers({});
                          setCurrentScreen(3.5); // Open Triage Health Check Screen
                          return;
                        }
                      } catch (err) {
                        console.warn("Could not load triage questions, proceeding to detailed questionnaire", err);
                      } finally {
                        setTriageLoading(false);
                      }
                      setQuestionStepIndex(0);
                      setCurrentScreen(4); // Fallback to cosmetic questionnaire
                    }}
                    disabled={!selectedVariant || triageLoading}
                    className="sm:flex-1 bg-[#65A30D] hover:bg-[#111315] disabled:bg-slate-200 disabled:text-slate-400 text-white font-black py-3.5 px-5 rounded-2xl shadow-lg shadow-[#65A30D]/20 transition flex items-center justify-center gap-2 text-sm"
                  >
                    {triageLoading ? 'Loading Checks...' : 'Start Device Evaluation'} <ArrowRight className="w-4 h-4" />
                  </button>
                </div>
              </div>
            ) : (
              <div className="text-center py-16 text-[#64748B] text-xs">
                ← Tap a phone model on the left to view available storage and base prices.
              </div>
            )}
          </div>
        </div>
      </div>
    )}

    {/* ================= SCREEN 3.5: INITIAL HEALTH CHECK TRIAGE QUESTIONS ================= */}
    {currentScreen === 3.5 && (
      <div className="space-y-6 animate-fade-in max-w-2xl mx-auto">
        <div className="glass-panel rounded-3xl p-6 sm:p-8 shadow-sm space-y-6">
          <div className="flex items-center justify-between border-b border-slate-100 pb-4">
            <div>
              <span className="text-[10px] font-black uppercase text-[#65A30D] bg-[#F2FCE2] px-2.5 py-0.5 rounded-full border border-[#65A30D]/20">
                Initial Health Check
              </span>
              <h3 className="text-xl font-black text-[#111315] mt-1.5">
                {selectedModel?.name} ({selectedVariant?.ram ? `${selectedVariant.ram} / ` : ''}{selectedVariant?.storage})
              </h3>
              <p className="text-xs text-[#64748B]">
                Please answer these preliminary functional questions accurately to determine your initial evaluation offer.
              </p>
            </div>
          </div>

          {/* Questions List */}
          <div className="space-y-5">
            {getVisibleTriageQuestions().map((q, idx) => {
              const currentVal = triageAnswers[q.code] || '';
              const isNo = currentVal === 'NO';
              const isYes = currentVal === 'YES';

              return (
                <div key={q.id || q.code} className="p-4 rounded-2xl bg-white border border-slate-200/80 shadow-sm space-y-3">
                  <div className="flex items-start justify-between gap-3">
                    <div>
                      <h4 className="font-extrabold text-sm text-[#111315]">
                        {idx + 1}. {q.question_text}
                      </h4>
                      {q.subtitle && (
                        <p className="text-xs text-[#64748B] mt-1 leading-relaxed">
                          {q.subtitle}
                        </p>
                      )}
                    </div>
                  </div>

                  {/* Yes / No Choice Buttons */}
                  <div className="grid grid-cols-2 gap-3 pt-1">
                    <button
                      type="button"
                      onClick={() => handleTriageAnswer(q.code, 'YES')}
                      className={`py-3 px-4 rounded-xl border-2 font-black text-xs flex items-center justify-center gap-2 transition ${isYes
                        ? 'bg-[#F2FCE2] border-[#65A30D] text-[#65A30D] shadow-sm'
                        : 'bg-white border-slate-200 text-slate-600 hover:border-slate-300'
                        }`}
                    >
                      <Check className="w-4 h-4" />
                      Yes
                    </button>

                    <button
                      type="button"
                      onClick={() => handleTriageAnswer(q.code, 'NO')}
                      className={`py-3 px-4 rounded-xl border-2 font-black text-xs flex items-center justify-center gap-2 transition ${isNo
                        ? 'bg-rose-50 border-rose-500 text-rose-600 shadow-sm'
                        : 'bg-white border-slate-200 text-slate-600 hover:border-slate-300'
                        }`}
                    >
                      <X className="w-4 h-4" />
                      No
                    </button>
                  </div>
                </div>
              );
            })}
          </div>

          {/* Navigation Buttons */}
          <div className="flex items-center justify-between pt-4 border-t border-slate-100">
            <button
              type="button"
              onClick={() => setCurrentScreen(3)}
              className="flex items-center gap-1.5 text-xs font-black text-[#111315] glass-card hover:bg-white px-4 py-2.5 rounded-xl transition"
            >
              <ArrowLeft className="w-3.5 h-3.5" /> Back to Variants
            </button>

            <button
              type="button"
              disabled={!canProceedTriage()}
              onClick={() => {
                const firstTwoNo = triageQuestions.slice(0, 2).some((q) => triageAnswers[q.code] === 'NO')
                  || triageQuestions.some((q) => q.skip_to_summary_on_no && triageAnswers[q.code] === 'NO');
                if (firstTwoNo) {
                  setSelectedOptionCodes([]);
                  computeValuation(triageAnswers);
                  return;
                }

                const sourceSteps = rawQuestionSteps.length > 0 ? rawQuestionSteps : questionSteps;
                const nextSteps = buildFilteredQuestionSteps(sourceSteps, selectedModel, triageQuestions, triageAnswers, selectedOptionCodes);
                setQuestionSteps(nextSteps);

                if (!isWarrantyAllowed(selectedModel, triageQuestions, triageAnswers)) {
                  const warrantyCodes = new Set();
                  for (const cat of sourceSteps) {
                    const isWarrCat = isWarrantyCategory(cat);
                    for (const o of (cat?.options || [])) {
                      if (isWarrCat || o?.is_warranty) warrantyCodes.add(o.code);
                    }
                  }
                  setSelectedOptionCodes(prev => prev.filter(c => !warrantyCodes.has(c) && !String(c || '').toUpperCase().startsWith('WARRANTY_')));
                }

                // Proceed to cosmetic defect questionnaire
                setQuestionStepIndex(0);
                setCurrentScreen(4);
              }}
              className="flex items-center gap-1.5 text-xs font-black text-white bg-[#65A30D] hover:bg-[#111315] disabled:opacity-40 disabled:cursor-not-allowed px-6 py-2.5 rounded-xl shadow-md shadow-[#65A30D]/20 transition"
            >
              Continue Evaluation <ArrowRight className="w-3.5 h-3.5" />
            </button>
          </div>
        </div>
      </div>
    )}

    {/* ================= SCREEN 4: DYNAMIC QUESTIONNAIRE (STEPS 2-10) ================= */}
    {currentScreen === 4 && (
      questionSteps.length === 0 ? (
        <div className="glass-panel rounded-3xl p-8 max-w-xl mx-auto text-center space-y-4">
          <div className="w-12 h-12 rounded-full bg-[#F2FCE2] text-[#65A30D] flex items-center justify-center mx-auto border border-[#65A30D]/20 animate-spin">
            <Clock className="w-6 h-6" />
          </div>
          <h4 className="font-black text-sm text-[#111315]">Loading Evaluation Questions...</h4>
          <p className="text-xs text-[#64748B]">Preparing the condition checklist for your device.</p>
          <button
            onClick={async () => {
              try {
                const qSteps = await api.getConditionCategories(false, selectedBrand?.id || '');
                const clean = deduplicateSteps(qSteps);
                setRawQuestionSteps(clean);
                setQuestionSteps(buildFilteredQuestionSteps(clean, selectedModel, triageQuestions, triageAnswers));
              } catch (_) { }
            }}
            className="text-xs font-bold text-[#65A30D] underline hover:text-[#111315]"
          >
            Tap here if it does not load automatically
          </button>
        </div>
      ) : (
        <div className="space-y-5 animate-fade-in max-w-3xl mx-auto">
          {(() => {
            const currentCat = questionSteps[questionStepIndex] || questionSteps[0];
            if (!currentCat) return null;

            return (
              <div className="glass-panel rounded-3xl p-5 sm:p-7 shadow-sm space-y-5">

                {/* Step indicator header */}
                <div className="flex items-center justify-between border-b border-white/80 pb-3">
                  <div className="flex items-center gap-3">
                    {currentCat.image_base64 && (
                      <div className="w-11 h-11 rounded-xl bg-white border border-slate-200/80 p-1.5 flex items-center justify-center shrink-0 shadow-sm">
                        <img
                          src={formatImageSrc(currentCat.image_base64)}
                          alt={currentCat.name}
                          className="max-w-full max-h-full object-contain"
                        />
                      </div>
                    )}
                    <div>
                      <span className="text-[10px] font-black uppercase text-[#65A30D] bg-[#F2FCE2] px-2.5 py-0.5 rounded-full border border-[#65A30D]/20">
                        Step {questionStepIndex + 1} of {questionSteps.length}
                      </span>
                      <h3 className="text-lg sm:text-xl font-black text-[#111315] mt-1">
                        {selectedModel?.name} — {currentCat.name}
                      </h3>
                      <p className="text-xs text-[#64748B]">{currentCat.subtitle || 'Choose device condition'}</p>
                    </div>
                  </div>
                  <span className="text-xs font-black text-[#64748B]">
                    {questionStepIndex + 1}/{questionSteps.length}
                  </span>
                </div>

                {/* Pro tip card if configured */}
                {currentCat.pro_tip && (
                  <div className="bg-[#FFFBEB] border border-[#F59E0B]/30 rounded-2xl p-3 flex items-start gap-2.5 text-xs text-[#92400E]">
                    <HelpCircle className="w-4 h-4 text-[#F59E0B] shrink-0 mt-0.5" />
                    <div>
                      <strong className="block font-black">Pro Tip:</strong>
                      <span>{currentCat.pro_tip}</span>
                    </div>
                  </div>
                )}

                {/* Question Options Cards */}
                <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3.5 pt-1">
                  {currentCat.options?.map((opt) => {
                    const isSelected = selectedOptionCodes.includes(opt.code);
                    return (
                      <div
                        key={opt.id}
                        onClick={() => toggleOptionCode(opt.code, opt.exclusive_group)}
                        className={`cursor-pointer rounded-2xl p-3.5 transition flex flex-col justify-between active:scale-[0.98] select-none ${isSelected
                          ? opt.is_rejection
                            ? 'border-2 border-rose-600 bg-rose-50/90 shadow-md ring-2 ring-rose-500/20'
                            : 'border-2 border-[#65A30D] bg-[#F2FCE2]/90 shadow-md ring-2 ring-[#65A30D]/20'
                          : 'glass-card glass-card-hover'
                          }`}
                      >
                        {/* Top Indicator */}
                        <div className="flex justify-between items-center mb-2">
                          <span className={`text-[10px] font-black uppercase px-2 py-0.5 rounded-full ${isSelected
                            ? opt.is_rejection ? 'bg-rose-600 text-white' : 'bg-[#65A30D] text-white'
                            : 'bg-white/80 text-slate-700 border border-white'
                            }`}>
                            {isSelected ? '✓ Selected' : 'Tap to select'}
                          </span>
                          <div className={`w-5 h-5 rounded-full border-2 flex items-center justify-center ${isSelected ? 'border-[#65A30D] bg-[#65A30D] text-white' : 'border-slate-300 bg-white'
                            }`}>
                            {isSelected && <Check className="w-3 h-3 stroke-[3]" />}
                          </div>
                        </div>

                        {/* Visual Image */}
                        <div className="w-full h-32 sm:h-36 rounded-xl bg-white/80 border border-white overflow-hidden flex items-center justify-center p-2 mb-2 shadow-inner">
                          {opt.image_base64 ? (
                            <img src={formatImageSrc(opt.image_base64)} alt={opt.title} className="max-h-full max-w-full object-contain" />
                          ) : (
                            <Smartphone className="w-10 h-10 text-slate-300" />
                          )}
                        </div>

                        <div>
                          <h5 className="font-black text-xs sm:text-sm text-[#111315] leading-snug">{opt.title}</h5>
                          {opt.description && (
                            <p className="text-[10px] text-[#64748B] mt-0.5 line-clamp-1">{opt.description}</p>
                          )}
                          <div className="flex items-center justify-between mt-2 pt-2 border-t border-white/80 text-[10px]">
                            <span className="text-[#64748B] font-semibold">Verification:</span>
                            {opt.is_rejection ? (
                              <span className="font-black text-rose-600">Critical Check</span>
                            ) : opt.is_accessory_bonus ? (
                              <span className="font-black text-[#65A30D]">✓ Accessory Included</span>
                            ) : isSelected ? (
                              <span className="font-black text-[#65A30D]">✓ Selected</span>
                            ) : (
                              <span className="font-semibold text-[#64748B]">Verified at Doorstep</span>
                            )}
                          </div>
                        </div>
                      </div>
                    );
                  })}
                </div>

                {/* Custom Defect / Special Note for this Step */}
                <div className="glass-card p-4 rounded-2xl border border-white mt-4">
                  <div className="flex items-center gap-2 mb-2">
                    <FileText className="w-4 h-4 text-[#65A30D]" />
                    <span className="text-xs font-black text-[#111315]">Other {currentCat?.name || 'Condition'} Issue or Detail (Optional):</span>
                  </div>
                  <textarea
                    rows={2}
                    value={stepCustomNotes[currentCat?.name || ''] || ''}
                    onChange={(e) => {
                      const val = e.target.value;
                      if (currentCat?.name) {
                        setStepCustomNotes(prev => ({ ...prev, [currentCat.name]: val }));
                      }
                    }}
                    placeholder={`Describe any other minor defect or remark for ${String(currentCat?.name || 'this step').toLowerCase()}...`}
                    className="w-full text-xs p-3 rounded-xl border border-slate-200 bg-white/90 focus:outline-none focus:ring-2 focus:ring-[#65A30D]/40 placeholder:text-slate-400"
                  />
                </div>

                {/* Smart Warning Banner if Invoice Bill not selected and Warranty = YES in Triage */}
                {isWarrantyAllowed(selectedModel, triageQuestions, triageAnswers) &&
                  currentCat?.options?.some(o => String(o?.code || '').toLowerCase().includes('bill')) &&
                  !selectedOptionCodes.some(c => String(c || '').toLowerCase().includes('bill')) && (
                    <div className="bg-[#FFFBEB] border border-[#F59E0B]/40 rounded-2xl p-3 flex items-center gap-2 text-xs text-[#92400E]">
                      <AlertTriangle className="w-4 h-4 text-[#F59E0B] shrink-0" />
                      <span>Original Invoice Bill is required to verify valid warranty at doorstep pickup.</span>
                    </div>
                  )}

                {/* Navigation Buttons: Previous & Continue */}
                <div className="flex items-center justify-between pt-4 border-t border-white/80">
                  <button
                    onClick={() => {
                      if (questionStepIndex > 0) {
                        setQuestionStepIndex(questionStepIndex - 1);
                      } else {
                        setCurrentScreen(triageQuestions.length > 0 ? 3.5 : 3);
                      }
                    }}
                    className="flex items-center gap-1.5 text-xs font-black text-[#111315] glass-card hover:bg-white px-4 py-2.5 rounded-xl transition"
                  >
                    <ArrowLeft className="w-3.5 h-3.5" /> Previous
                  </button>

                  <button
                    onClick={() => {
                      const selType = String(currentCat.selection_type || 'SINGLE').toUpperCase();
                      const isOptionalMulti = selType === 'MULTIPLE' || selType === 'ACCESSORY';
                      if (!isOptionalMulti && currentCat.is_mandatory && currentCat.options?.length > 0) {
                        const hasSelection = currentCat.options.some(o => selectedOptionCodes.includes(o.code));
                        if (!hasSelection) {
                          alert(`Please complete step: "${currentCat.name}" before proceeding.`);
                          return;
                        }
                      }
                      if (questionStepIndex < questionSteps.length - 1) {
                        setQuestionStepIndex(questionStepIndex + 1);
                      } else {
                        computeValuation(); // Finished questions, compute quote
                      }
                    }}
                    className="flex items-center gap-1.5 text-xs font-black text-white bg-[#65A30D] hover:bg-[#111315] px-6 py-2.5 rounded-xl shadow-md shadow-[#65A30D]/20 transition"
                  >
                    {questionStepIndex === questionSteps.length - 1 ? 'Get Estimated Quote' : 'Continue'} <ArrowRight className="w-3.5 h-3.5" />
                  </button>
                </div>

              </div>
            );
          })()}
        </div>
      ))}

    {/* ================= SCREEN 5: FINAL VALUATION & DOORSTEP BOOKING ================= */}
    {currentScreen === 5 && valuationResult && (
      <div className="max-w-xl mx-auto space-y-6 animate-fade-in text-xs">

        {/* ================= TOP SECTION: DOORSTEP ADDRESS & PICKUP BOOKING ================= */}
        {currentUser ? (
          <div className="bg-white rounded-3xl p-5 sm:p-6 shadow-sm border border-slate-200/80 space-y-4">
            {/* Address Header */}
            <div className="flex items-start justify-between gap-3 border-b border-slate-100 pb-3">
              <div className="space-y-1">
                <div className="flex items-center gap-2">
                  <span className="font-extrabold text-sm sm:text-base text-slate-900">
                    {customerName || currentUser.full_name || 'Customer'}
                  </span>
                  <span className="text-slate-300">|</span>
                  <span className="font-bold text-xs text-slate-600">
                    {customerPhone || currentUser.phone}
                  </span>
                </div>
                {!isEditingAddress ? (
                  <div className="space-y-0.5">
                    <p className="text-xs text-slate-600 leading-relaxed">
                      {pickupAddress
                        ? `${pickupAddress}, ${pickupCity} ${pickupPincode}`
                        : `${currentUser.default_address || ''}, ${currentUser.city || ''} ${currentUser.pincode || ''}` || 'Doorstep Pickup Address'}
                    </p>
                    {alternatePhone.trim() && (
                      <p className="text-[11px] font-semibold text-slate-500">
                        Alt. Contact: {alternatePhone.trim()}
                      </p>
                    )}
                  </div>
                ) : null}
              </div>
              <button
                type="button"
                onClick={() => setIsEditingAddress(!isEditingAddress)}
                className="text-xs font-bold text-[#65A30D] hover:text-[#111315] px-2.5 py-1 rounded-lg bg-emerald-50 border border-emerald-200 transition shrink-0"
              >
                {isEditingAddress ? 'Done' : 'Change Address'}
              </button>
            </div>

            {/* Address Edit Form (if toggled) */}
            {isEditingAddress && (
              <div className="space-y-2.5 pt-1 animate-fade-in">
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                  <div>
                    <label className="block text-[11px] font-bold text-slate-600 mb-1">Mobile Number *</label>
                    <input
                      type="tel"
                      maxLength={10}
                      value={customerPhone}
                      onChange={(e) => setCustomerPhone(e.target.value.replace(/\D/g, '').slice(0, 10))}
                      placeholder="10-digit mobile number"
                      className="w-full p-2 text-xs rounded-xl border border-slate-200 font-bold"
                    />
                  </div>
                  <div>
                    <label className="block text-[11px] font-bold text-slate-600 mb-1">Alternative Contact (Optional)</label>
                    <input
                      type="tel"
                      maxLength={10}
                      value={alternatePhone}
                      onChange={(e) => setAlternatePhone(e.target.value.replace(/\D/g, '').slice(0, 10))}
                      placeholder="Optional 10-digit number"
                      className="w-full p-2 text-xs rounded-xl border border-slate-200 font-bold"
                    />
                  </div>
                </div>
                <div className="flex items-center justify-between">
                  <label className="text-[11px] font-bold text-slate-600">Doorstep Street Address</label>
                  <button
                    type="button"
                    onClick={handleDetectLocation}
                    disabled={detectingLocation}
                    className="text-[10px] font-bold text-emerald-800 bg-emerald-50 hover:bg-emerald-100 px-2 py-0.5 rounded border border-emerald-200 transition"
                  >
                    {detectingLocation ? 'Detecting GPS...' : '📍 Use GPS Location'}
                  </button>
                </div>
                <textarea
                  rows={2}
                  value={pickupAddress}
                  onChange={(e) => setPickupAddress(e.target.value)}
                  placeholder="Door No, Flat/House Name, Street Name, Landmark"
                  className="w-full p-2.5 text-xs rounded-xl border border-slate-200 focus:outline-none focus:ring-2 focus:ring-[#65A30D]/30 font-medium"
                />
                <div className="grid grid-cols-2 gap-2">
                  <input
                    type="text"
                    value={pickupCity}
                    onChange={(e) => setPickupCity(e.target.value.replace(/[^a-zA-Z\s.-]/g, ''))}
                    placeholder="City (letters only)"
                    className="p-2 text-xs rounded-xl border border-slate-200 font-bold"
                  />
                  <input
                    type="text"
                    maxLength={6}
                    value={pickupPincode}
                    onChange={(e) => {
                      const val = e.target.value.replace(/\D/g, '').slice(0, 6);
                      setPickupPincode(val);
                      if (val.length === 6) verifyPincode(val);
                      else setPincodeInfo(null);
                    }}
                    placeholder="PIN Code (e.g. 605008)"
                    className="p-2 text-xs rounded-xl border border-slate-200 font-mono font-bold"
                  />
                </div>
                {pincodeLoading && (
                  <p className="text-[11px] text-slate-500 font-semibold">Checking pincode serviceability...</p>
                )}
                {!pincodeLoading && pincodeInfo && (
                  <div
                    className={`p-2 rounded-xl text-[11px] font-bold border ${pincodeInfo.valid && pincodeInfo.serviceable !== false
                      ? 'bg-emerald-50 border-emerald-200 text-emerald-800'
                      : 'bg-rose-50 border-rose-200 text-rose-700'
                      }`}
                  >
                    {pincodeInfo.valid && pincodeInfo.serviceable !== false ? '✓ ' : '✗ '}
                    {pincodeInfo.message || (pincodeInfo.serviceable !== false ? 'Doorstep pickup available' : 'Not deliverable in this pincode')}
                  </div>
                )}
                {/* Payment / Payout Preference Selector */}
                <div className="pt-1 space-y-1.5">
                  <label className="block text-[11px] font-black text-slate-700">Payout Preference:</label>
                  <div className="grid grid-cols-3 gap-2">
                    <button
                      type="button"
                      onClick={() => setBeneficiaryType('UPI')}
                      className={`p-2 rounded-xl border text-center transition ${beneficiaryType === 'UPI'
                        ? 'border-[#65A30D] bg-[#F2FCE2] text-[#111315] font-bold shadow-xs'
                        : 'border-slate-200 bg-white text-slate-600 hover:border-slate-300'
                        }`}
                    >
                      <span className="block text-[11px] font-extrabold">Instant UPI</span>
                      <span className="text-[9px] text-slate-400">GPay/PhonePe</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => setBeneficiaryType('BANK')}
                      className={`p-2 rounded-xl border text-center transition ${beneficiaryType === 'BANK'
                        ? 'border-[#65A30D] bg-[#F2FCE2] text-[#111315] font-bold shadow-xs'
                        : 'border-slate-200 bg-white text-slate-600 hover:border-slate-300'
                        }`}
                    >
                      <span className="block text-[11px] font-extrabold">Bank Transfer</span>
                      <span className="text-[9px] text-slate-400">NEFT / IMPS</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => setBeneficiaryType('CASH')}
                      className={`p-2 rounded-xl border text-center transition ${beneficiaryType === 'CASH'
                        ? 'border-[#65A30D] bg-[#F2FCE2] text-[#111315] font-bold shadow-xs'
                        : 'border-slate-200 bg-white text-slate-600 hover:border-slate-300'
                        }`}
                    >
                      <span className="block text-[11px] font-extrabold">Cash on Pickup</span>
                      <span className="text-[9px] text-[#65A30D] font-bold">In-app OTP</span>
                    </button>
                  </div>
                </div>

                {beneficiaryType === 'UPI' && (
                  <div className="space-y-2">
                    <div className="grid grid-cols-2 gap-2">
                      <button
                        type="button"
                        onClick={() => {
                          setUpiInputMode('NUMBER');
                          if (!beneficiaryUpiId.trim() || beneficiaryUpiId.includes('@')) {
                            const regDigits = String(customerPhone || currentUser?.phone || '').replace(/\D/g, '');
                            if (regDigits.length >= 10) setBeneficiaryUpiId(regDigits.slice(-10));
                          }
                        }}
                        className={`py-1.5 text-[11px] font-bold rounded-xl border transition ${
                          upiInputMode === 'NUMBER'
                            ? 'border-[#65A30D] bg-[#F2FCE2] text-[#111315]'
                            : 'border-slate-200 bg-white text-slate-500'
                        }`}
                      >
                        UPI Number
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setUpiInputMode('ID');
                          const saved = currentUser?.default_upi_id || '';
                          if (saved.includes('@')) {
                            setBeneficiaryUpiId(saved);
                          } else if (!beneficiaryUpiId.includes('@')) {
                            setBeneficiaryUpiId('');
                          }
                        }}
                        className={`py-1.5 text-[11px] font-bold rounded-xl border transition ${
                          upiInputMode === 'ID'
                            ? 'border-[#65A30D] bg-[#F2FCE2] text-[#111315]'
                            : 'border-slate-200 bg-white text-slate-500'
                        }`}
                      >
                        UPI ID
                      </button>
                    </div>
                    <div>
                      <label className="block text-[11px] font-bold text-slate-600 mb-0.5">
                        {upiInputMode === 'NUMBER'
                          ? 'UPI Mobile Number (GPay / PhonePe / Paytm) *'
                          : 'Instant UPI ID for Doorstep Transfer *'}
                      </label>
                      <input
                        type={upiInputMode === 'NUMBER' ? 'tel' : 'text'}
                        inputMode={upiInputMode === 'NUMBER' ? 'numeric' : 'text'}
                        maxLength={upiInputMode === 'NUMBER' ? 10 : undefined}
                        value={beneficiaryUpiId}
                        onChange={(e) =>
                          setBeneficiaryUpiId(
                            upiInputMode === 'NUMBER'
                              ? e.target.value.replace(/\D/g, '').slice(0, 10)
                              : e.target.value
                          )
                        }
                        placeholder={upiInputMode === 'NUMBER' ? 'e.g. 9876543210' : 'e.g. name@okaxis'}
                        className="w-full p-2 text-xs rounded-xl border border-slate-200 font-mono"
                      />
                    </div>
                  </div>
                )}

                {beneficiaryType === 'BANK' && (
                  <div className="space-y-2">
                    <div>
                      <label className="block text-[11px] font-bold text-slate-600 mb-0.5">Account Number</label>
                      <input
                        type="text"
                        value={beneficiaryAccountNo}
                        onChange={(e) => setBeneficiaryAccountNo(e.target.value)}
                        placeholder="e.g. 50100234567890"
                        className="w-full p-2 text-xs rounded-xl border border-slate-200 font-mono"
                      />
                    </div>
                    <div className="grid grid-cols-2 gap-2">
                      <input
                        type="text"
                        value={beneficiaryIfsc}
                        onChange={(e) => setBeneficiaryIfsc(e.target.value.toUpperCase())}
                        placeholder="IFSC Code (e.g. HDFC0001234)"
                        className="p-2 text-xs rounded-xl border border-slate-200 font-mono font-bold"
                      />
                      <input
                        type="text"
                        value={beneficiaryName}
                        onChange={(e) => setBeneficiaryName(e.target.value)}
                        placeholder="Account Holder Name"
                        className="p-2 text-xs rounded-xl border border-slate-200 font-bold"
                      />
                    </div>
                  </div>
                )}

                {beneficiaryType === 'CASH' && (
                  <div className="p-2.5 rounded-xl bg-amber-50 border border-amber-200/70 text-[11px] text-amber-900 flex items-start gap-2">
                    <Banknote className="w-4 h-4 text-amber-600 shrink-0 mt-0.5" />
                    <div>
                      <span className="font-extrabold block">Cash on Pickup Chosen:</span>
                      <span>Our agent will hand over physical cash during doorstep pickup. You will verify via a 4-digit code shown in your tracking screen.</span>
                    </div>
                  </div>
                )}
              </div>
            )}

            {/* Pickup Booking */}
            <div className="space-y-3 pt-1">
              <div>
                <h4 className="font-black text-sm text-[#111315]">Pickup Booking</h4>
                <p className="text-[11px] font-bold text-slate-500 mt-0.5">Choose a pickup date</p>
              </div>

              {/* Horizontal Date Pills */}
              <div className="flex gap-2.5 overflow-x-auto pb-1.5 scrollbar-none">
                {getUpcomingDates().map((dt) => {
                  const isSelected = pickupDate === dt.iso;
                  return (
                    <button
                      key={dt.iso}
                      type="button"
                      onClick={() => setPickupDate(dt.iso)}
                      className={`flex-shrink-0 w-20 py-2.5 px-1.5 rounded-2xl border-2 flex flex-col items-center justify-center transition active:scale-95 ${isSelected
                        ? 'border-slate-900 bg-slate-900 text-white shadow-md'
                        : 'border-slate-200 bg-white text-slate-700 hover:border-slate-300'
                        }`}
                    >
                      <span className={`text-[10px] font-bold uppercase tracking-wider ${isSelected ? 'text-emerald-400' : 'text-slate-400'}`}>
                        {dt.month}
                      </span>
                      <span className="text-xl font-black my-0.5 leading-none">
                        {dt.dayNum}
                      </span>
                      <span className={`text-[10px] font-extrabold uppercase ${isSelected ? 'text-slate-200' : 'text-slate-500'}`}>
                        {dt.dayOfWeek}
                      </span>
                    </button>
                  );
                })}
              </div>

              {/* Pickup Slot Selector */}
              <div className="space-y-1.5 pt-1">
                <p className="text-[11px] font-bold text-slate-500">Choose a pickup slot</p>
                <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
                  {[
                    { id: 'Morning (10:00 AM - 1:00 PM)', label: 'Morning', time: '10 AM - 1 PM' },
                    { id: 'Afternoon (1:00 PM - 5:00 PM)', label: 'Afternoon', time: '1 PM - 5 PM' },
                    { id: 'Evening (5:00 PM - 8:00 PM)', label: 'Evening', time: '5 PM - 8 PM' },
                  ].map((slot) => {
                    const isSelected = pickupSlot === slot.id;
                    return (
                      <button
                        key={slot.id}
                        type="button"
                        onClick={() => setPickupSlot(slot.id)}
                        className={`p-2.5 rounded-xl border-2 font-bold text-left transition flex flex-col justify-center ${isSelected
                          ? 'border-[#65A30D] bg-[#F2FCE2] text-[#111315]'
                          : 'border-slate-200 bg-white text-slate-600 hover:border-slate-300'
                          }`}
                      >
                        <span className="text-xs font-black">{slot.label}</span>
                        <span className="text-[10px] opacity-75">{slot.time}</span>
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* Book Pickup Button */}
              <div className="pt-2">
                <button
                  type="button"
                  onClick={handleSubmitBooking}
                  disabled={submitting}
                  className="w-full bg-[#65A30D] hover:bg-[#111315] text-white font-black py-3.5 rounded-2xl shadow-lg shadow-[#65A30D]/20 transition flex items-center justify-center gap-2 text-sm"
                >
                  {submitting ? 'Booking Pickup...' : 'Book Pickup'}
                </button>
              </div>
            </div>
          </div>
        ) : (
          /* Guest / Not Logged In View */
          <div className="bg-white rounded-3xl p-6 shadow-sm border border-slate-200/80 text-center space-y-4">
            <div className="w-12 h-12 bg-[#F2FCE2] text-[#65A30D] rounded-2xl flex items-center justify-center mx-auto shadow-sm">
              <Truck className="w-6 h-6" />
            </div>
            <div>
              <h3 className="text-base font-extrabold text-[#111315]">Doorstep Pickup & Instant Payout</h3>
              <p className="text-xs text-[#64748B] mt-1 max-w-sm mx-auto">
                Login to book your doorstep pickup slot, save delivery address, and receive cash or UPI directly.
              </p>
            </div>
            <button
              type="button"
              onClick={() => {
                if (onOpenAuth) onOpenAuth();
              }}
              className="w-full py-3.5 px-6 rounded-2xl bg-[#65A30D] hover:bg-[#111315] text-white font-black text-sm shadow-lg shadow-[#65A30D]/20 transition flex items-center justify-center gap-2"
            >
              Login to Proceed / Book Pickup <ArrowRight className="w-4 h-4" />
            </button>
          </div>
        )}

        {/* ================= LOWER SECTION: SELL NOW FOR AMAZING PRICE ================= */}
        <div className="space-y-3">
          <h3 className="text-center font-extrabold text-base sm:text-lg text-[#111315]">
            Sell Now For Amazing price
          </h3>

          <div className="bg-white rounded-3xl p-6 sm:p-7 shadow-sm border border-slate-200/80 text-center space-y-4">
            {/* Centered Device Graphic */}
            <div className="w-24 h-24 mx-auto flex items-center justify-center">
              {selectedModel?.image_base64 ? (
                <img
                  src={formatImageSrc(selectedModel.image_base64)}
                  alt={selectedModel.name}
                  className="max-h-full max-w-full object-contain drop-shadow"
                />
              ) : (
                <Smartphone className="w-16 h-16 text-slate-400 stroke-1" />
              )}
            </div>

            <div>
              <h4 className="font-extrabold text-base text-[#111315]">
                {selectedBrand?.name || valuationResult.brand} {selectedModel?.name || valuationResult.model} ({selectedVariant?.storage || valuationResult.variant})
              </h4>
              <p className="text-xs text-slate-500 font-semibold mt-1">
                Instantly Sell And Get
              </p>
              <div className="text-3xl sm:text-4xl font-black text-slate-900 tracking-tight mt-1">
                ₹ {Number(valuationResult.estimated_price).toLocaleString('en-IN')}
              </div>
              {/* Thin readable disclaimer text */}
              <p className="text-[11px] font-normal text-slate-400 mt-1.5 max-w-sm mx-auto leading-normal">
                * Note: Final buyback price may vary during doorstep physical evaluation based on actual device inspection.
              </p>
            </div>

            {/* BEST PRICE Section */}
            <div className="border-t border-slate-100 pt-3 text-left space-y-2">
              <span className="text-[10px] font-black uppercase tracking-wider text-rose-500 block">
                BEST PRICE
              </span>
              <div className="flex items-center justify-between text-xs py-0.5">
                <span className="text-slate-500">Get Value</span>
                <span className="font-black text-slate-800">₹ {Number(valuationResult.estimated_price).toLocaleString('en-IN')}</span>
              </div>
              <div className="flex items-center justify-between text-xs py-0.5">
                <span className="text-slate-500 font-medium">Get value</span>
                <span className="font-black text-slate-800">₹ {Number(valuationResult.estimated_price).toLocaleString('en-IN')}</span>
              </div>
            </div>

            {/* View Evaluation Summary Link / Button */}
            <button
              type="button"
              onClick={() => setSummaryModalOpen(true)}
              className="w-full py-2.5 px-4 rounded-xl border border-slate-200 hover:bg-slate-50 text-xs font-bold text-slate-700 transition flex items-center justify-center gap-1.5"
            >
              <span>View Evaluation Summary</span>
              <ChevronRight className="w-4 h-4 text-slate-400" />
            </button>

            {/* Our assurance win your trust */}
            <div className="pt-4 border-t border-slate-100 text-left space-y-3">
              <h5 className="font-extrabold text-xs sm:text-sm text-center text-slate-900">
                Our assurance win your trust
              </h5>

              <div className="grid grid-cols-2 gap-3 pt-1">
                <div className="flex items-center gap-2.5 p-2 rounded-xl bg-slate-50/80 border border-slate-100">
                  <Truck className="w-6 h-6 text-slate-700 shrink-0 stroke-[1.5]" />
                  <span className="text-[10px] sm:text-[11px] font-bold text-slate-700 leading-tight">
                    Hassle-Less Doorstep Free Pickup
                  </span>
                </div>
                <div className="flex items-center gap-2.5 p-2 rounded-xl bg-slate-50/80 border border-slate-100">
                  <ShieldCheck className="w-6 h-6 text-slate-700 shrink-0 stroke-[1.5]" />
                  <span className="text-[10px] sm:text-[11px] font-bold text-slate-700 leading-tight">
                    Services offered across India
                  </span>
                </div>
                <div className="flex items-center gap-2.5 p-2 rounded-xl bg-slate-50/80 border border-slate-100">
                  <Sparkles className="w-6 h-6 text-slate-700 shrink-0 stroke-[1.5]" />
                  <span className="text-[10px] sm:text-[11px] font-bold text-slate-700 leading-tight">
                    Unbeatable Market Value
                  </span>
                </div>
                <div className="flex items-center gap-2.5 p-2 rounded-xl bg-slate-50/80 border border-slate-100">
                  <Banknote className="w-6 h-6 text-slate-700 shrink-0 stroke-[1.5]" />
                  <span className="text-[10px] sm:text-[11px] font-bold text-slate-700 leading-tight">
                    Instant Cash in Hand
                  </span>
                </div>
              </div>
            </div>

            {/* Edit Answers link */}
            <div className="pt-2">
              <button
                type="button"
                onClick={() => setCurrentScreen(4)}
                className="text-xs font-bold text-slate-500 hover:text-slate-800 transition"
              >
                ← Edit Questionnaire Answers
              </button>
            </div>
          </div>
        </div>

        {/* Evaluation Summary Modal */}
        {summaryModalOpen && (
          <ResponsiveModal
            isOpen={summaryModalOpen}
            onClose={() => setSummaryModalOpen(false)}
            title="Evaluation Summary"
          >
            <div className="space-y-4 text-xs">
              {/* Variant & Model Name Confirmation */}
              <div className="p-2.5 rounded-xl bg-slate-100 flex items-center justify-between">
                <span className="font-extrabold text-slate-800">
                  {valuationResult.brand} {valuationResult.model}
                </span>
                <span className="font-bold text-[#65A30D] bg-white px-2 py-0.5 rounded-md border border-slate-200">
                  {valuationResult.variant}
                </span>
              </div>

              <div className="p-3 bg-slate-50 rounded-xl space-y-2 border border-slate-100">
                <div className="flex justify-between items-center">
                  <span className="text-slate-600">Base Catalog Price (Flawless):</span>
                  <strong className="text-slate-900 font-bold">₹{Number(valuationResult.base_price).toLocaleString('en-IN')}</strong>
                </div>
                <div className="flex justify-between items-center">
                  <span className="text-slate-600">Condition Deductions:</span>
                  <strong className="text-rose-600 font-bold">
                    {Number(valuationResult.total_deduction ?? (Number(valuationResult.base_price) - Number(valuationResult.estimated_price))) > 0
                      ? `-₹${Number(valuationResult.total_deduction ?? (Number(valuationResult.base_price) - Number(valuationResult.estimated_price))).toLocaleString('en-IN')}`
                      : '₹0 (Mint condition)'}
                  </strong>
                </div>
                {Number(valuationResult.accessory_bonus || 0) > 0 && (
                  <div className="flex justify-between items-center">
                    <span className="text-slate-600">Accessory Bonus:</span>
                    <strong className="text-[#65A30D] font-bold">
                      +₹{Number(valuationResult.accessory_bonus).toLocaleString('en-IN')}
                    </strong>
                  </div>
                )}
                {Number(valuationResult.min_price || 0) > 0 && (Number(valuationResult.base_price) - Number(valuationResult.total_deduction || 0) < Number(valuationResult.min_price)) && (
                  <div className="flex justify-between items-center text-[11px]">
                    <span className="text-slate-500">Minimum Floor Protection:</span>
                    <strong className="text-emerald-700 font-bold">₹{Number(valuationResult.min_price).toLocaleString('en-IN')} min</strong>
                  </div>
                )}
                <div className="flex justify-between items-center">
                  <span className="text-slate-600">Doorstep Pickup Fee:</span>
                  {Number(valuationResult.doorstep_fee || 0) > 0 ? (
                    <strong className="text-rose-600 font-bold">-₹{Number(valuationResult.doorstep_fee).toLocaleString('en-IN')}</strong>
                  ) : (
                    <strong className="text-[#65A30D] font-bold">FREE</strong>
                  )}
                </div>
                <div className="flex justify-between items-center pt-2 border-t border-slate-200 text-sm">
                  <span className="font-black text-slate-900">Calculated Offer:</span>
                  <span className="font-black text-[#65A30D]">₹{Number(valuationResult.estimated_price).toLocaleString('en-IN')}</span>
                </div>
              </div>

              {/* Deductions Breakdown from Backend if available */}
              {Array.isArray(valuationResult.deductions) && valuationResult.deductions.length > 0 ? (
                <div>
                  <h6 className="font-bold text-slate-700 mb-1.5">Applied Condition Deductions:</h6>
                  <div className="space-y-1.5 max-h-48 overflow-y-auto">
                    {valuationResult.deductions.map((d, dIdx) => (
                      <div key={dIdx} className="flex items-center justify-between p-2 rounded-lg bg-rose-50/60 border border-rose-100 text-[11px]">
                        <div>
                          <span className="font-bold text-slate-800 block">{d.title}</span>
                          <span className="text-[10px] text-slate-500">{d.category} · {d.rule_type}</span>
                        </div>
                        <span className="font-mono font-bold text-rose-600 shrink-0">
                          -₹{Number(d.deduction_amount).toLocaleString('en-IN')}
                        </span>
                      </div>
                    ))}
                  </div>
                </div>
              ) : (
                <div>
                  <h6 className="font-bold text-slate-700 mb-1.5">Selected Condition Details:</h6>
                  <div className="space-y-1 max-h-48 overflow-y-auto">
                    {selectedOptionCodes.length === 0 ? (
                      <p className="text-slate-400 italic">No defects selected (Device in excellent / mint condition).</p>
                    ) : (
                      selectedOptionCodes.map((code) => (
                        <div key={code} className="flex items-center gap-2 p-1.5 rounded-lg bg-slate-50 text-[11px]">
                          <span className="w-1.5 h-1.5 rounded-full bg-slate-400"></span>
                          <span className="font-mono text-slate-700 font-semibold">{code.replace(/_/g, ' ')}</span>
                        </div>
                      ))
                    )}
                  </div>
                </div>
              )}

              <p className="text-[10px] text-slate-400 leading-relaxed italic">
                * All evaluations are verified at doorstep by an authorized ZUNO BuyBack technician prior to instant payment disbursement.
              </p>

              <button
                type="button"
                onClick={() => setSummaryModalOpen(false)}
                className="w-full py-2.5 bg-[#65A30D] text-white font-bold rounded-xl text-xs"
              >
                Close Summary
              </button>
            </div>
          </ResponsiveModal>
        )}

      </div>
    )}

    {/* ================= SCREEN 7: ORDER CONFIRMATION & TRACKING TIMELINE ================= */}
    {currentScreen === 7 && createdOrder && (
      <div className="max-w-xl mx-auto glass-panel rounded-3xl p-6 sm:p-8 shadow-sm space-y-6 animate-fade-in text-center">

        <div className="w-16 h-16 rounded-full bg-[#F2FCE2] text-[#65A30D] flex items-center justify-center mx-auto shadow-md shadow-[#65A30D]/20 border border-[#65A30D]/30">
          <CheckCircle2 className="w-9 h-9" />
        </div>

        <div>
          <h3 className="text-2xl font-black text-[#111315]">Pickup Booked Successfully!</h3>
          <p className="text-xs text-[#64748B] mt-1">Our certified technician will visit your location to inspect the device.</p>
        </div>

        {/* Request ID Badge */}
        <div className="glass-card rounded-2xl p-4 flex items-center justify-between">
          <div className="text-left">
            <span className="text-[10px] text-[#64748B] font-black uppercase">Request ID</span>
            <h4 className="text-lg font-black text-[#111315] font-mono">{createdOrder.sale_code}</h4>
          </div>
          <button
            onClick={() => {
              navigator.clipboard.writeText(createdOrder.sale_code);
              setCopiedCode(true);
              setTimeout(() => setCopiedCode(false), 2000);
            }}
            className="px-3 py-1.5 bg-white border border-[#65A30D]/30 rounded-xl text-xs font-black text-[#65A30D] hover:bg-[#F2FCE2] transition flex items-center gap-1 shadow-sm"
          >
            <Copy className="w-3.5 h-3.5" />
            <span>{copiedCode ? 'Copied!' : 'Copy'}</span>
          </button>
        </div>

        {/* 5-Stage Visual Timeline */}
        <div className="text-left space-y-4 pt-2">
          <h4 className="font-black text-sm text-[#111315]">Live Order Status:</h4>

          <div className="space-y-4 pl-3 border-l-2 border-[#65A30D]">
            <div className="relative pl-5">
              <div className="absolute -left-[19px] top-0.5 w-4 h-4 rounded-full bg-[#65A30D] ring-4 ring-[#F2FCE2]" />
              <strong className="text-xs text-[#111315] block font-black">1. Request Submitted</strong>
              <span className="text-[10px] text-[#64748B]">Valuation generated & details received</span>
            </div>

            <div className="relative pl-5">
              <div className="absolute -left-[19px] top-0.5 w-4 h-4 rounded-full bg-[#65A30D] ring-4 ring-[#F2FCE2]" />
              <strong className="text-xs text-[#111315] block font-black">2. Quote Generated</strong>
              <span className="text-[10px] text-[#65A30D] font-bold">Estimated ₹{Number(createdOrder.estimated_price).toLocaleString('en-IN')}</span>
            </div>

            <div className="relative pl-5">
              <div className="absolute -left-[19px] top-0.5 w-4 h-4 rounded-full bg-slate-300" />
              <strong className="text-xs text-[#64748B] block font-black">3. Pickup Scheduled</strong>
              <span className="text-[10px] text-[#64748B]">Assigned to field pickup specialist</span>
            </div>

            <div className="relative pl-5">
              <div className="absolute -left-[19px] top-0.5 w-4 h-4 rounded-full bg-slate-300" />
              <strong className="text-xs text-[#64748B] block font-black">4. Device Inspection</strong>
              <span className="text-[10px] text-[#64748B]">In-person hardware and IMEI verification</span>
            </div>

            <div className="relative pl-5">
              <div className="absolute -left-[19px] top-0.5 w-4 h-4 rounded-full bg-slate-300" />
              <strong className="text-xs text-[#64748B] block font-black">5. Final Price & Instant Payout</strong>
              <span className="text-[10px] text-[#64748B]">Direct transfer to {createdOrder.beneficiary_upi_id || 'Bank account'}</span>
            </div>
          </div>
        </div>

        <button
          onClick={() => {
            setCurrentScreen(1);
            setSelectedModel(null);
            setSelectedVariant(null);
            setSelectedOptionCodes([]);
          }}
          className="w-full bg-[#65A30D] hover:bg-[#111315] text-white font-black py-3.5 rounded-2xl shadow-lg transition text-xs"
        >
          Sell Another Device →
        </button>

      </div>
    )}

  </div>
);
}
