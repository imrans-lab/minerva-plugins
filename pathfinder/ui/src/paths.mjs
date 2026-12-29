// May 2025 OEWS, national annual 25th, 50th and 75th percentiles.
const wageRecords = {
  nurse: { occupation: "registered nurses", occupationCode: "29-1141", place: "US national", year: 2025,
    low: 80330, middle: 97550, high: 112350,
    source: "https://api.bls.gov/publicAPI/v1/timeseries/data/OEUN000000000000029114113" },
  cpa: { occupation: "accountants and auditors", occupationCode: "13-2011", place: "US national", year: 2025,
    low: 67020, middle: 83680, high: 109810,
    source: "https://api.bls.gov/publicAPI/v1/timeseries/data/OEUN000000000000013201113" },
  phys: { occupation: "mechanical engineers", occupationCode: "17-2141", place: "US national", year: 2025,
    low: 84130, middle: 104110, high: 132590,
    source: "https://api.bls.gov/publicAPI/v1/timeseries/data/OEUN000000000000017214113" },
  sales: { occupation: "sales engineers", occupationCode: "41-9031", place: "US national", year: 2025,
    low: 92890, middle: 124900, high: 161230,
    source: "https://api.bls.gov/publicAPI/v1/timeseries/data/OEUN000000000000041903113" },
  elec: { occupation: "electricians", occupationCode: "47-2111", place: "US national", year: 2025,
    low: 49430, middle: 63190, high: 83940,
    source: "https://api.bls.gov/publicAPI/v1/timeseries/data/OEUN000000000000047211113" },
  city: { occupation: "urban and regional planners", occupationCode: "19-3051", place: "US national", year: 2025,
    low: 72020, middle: 89320, high: 110030,
    source: "https://api.bls.gov/publicAPI/v1/timeseries/data/OEUN000000000000019305113" },
};

const pathCatalog = [
  {
    id: "nurse", name: "Nursing", color: "#f58ac0",
    needs: {"finish": 65, "calm": 70, "people": 50},
    debt: 0.5, risk: 0.1, upside: 0.25, desk: 0.1, known: 0.9, portability: 0.95,
    stages: ["Nursing program", "Hospital nurse", "Nurse specialist"],
    experiment: {"activity": "Try a public introductory nursing case study at home", "cost": "45 minutes, free", "learn": "Whether careful, step-by-step patient decisions interest you"},
  },
  {
    id: "cpa", name: "Accounting", color: "#8db7ff",
    needs: {"finish": 70, "think": 55},
    debt: 0.5, risk: 0.1, upside: 0.4, desk: 1.0, known: 0.95, portability: 0.85,
    stages: ["Accounting degree", "Licensed accountant", "Own practice"],
    experiment: {"activity": "Make a sample ledger for a school club using invented numbers", "cost": "1 hour, free", "learn": "Whether tidy, exact work feels good or dull"},
  },
  {
    id: "phys", name: "Physics", color: "#b79cff",
    needs: {"think": 75, "finish": 65},
    debt: 0.75, risk: 0.2, upside: 0.45, desk: 0.7, known: 0.85, portability: 0.15,
    stages: ["Physics degree", "Mechanical engineer", "Systems engineer"],
    experiment: {"activity": "Try part of a released physics contest paper", "cost": "45 minutes, free", "learn": "Whether difficult problems pull you in"},
  },
  {
    id: "sales", name: "Tech sales", color: "#43c6b7",
    needs: {"people": 68, "think": 50, "calm": 55},
    debt: 0.35, risk: 0.45, upside: 0.6, desk: 0.5, known: 0.6, portability: 0.7,
    stages: ["Any degree or trade", "Sales engineer", "Sales lead"],
    experiment: {"activity": "Explain a product you know to a friend and ask what was clear", "cost": "30 minutes, free", "learn": "Whether helping someone choose gives or takes energy"},
  },
  {
    id: "vid", name: "Science videos", color: "#f4e04d",
    needs: {"people": 62, "start": 72, "finish": 60},
    debt: 0.05, risk: 0.9, upside: 1.0, desk: 0.6, known: 0.25, portability: 1.0, partner: 1.0,
    stages: ["First 30 videos", "Small following", "Own media business"],
    experiment: {"activity": "Make a one-minute science video and share it privately with someone you trust", "cost": "1 hour, free", "learn": "Whether you want to make another"},
  },
  {
    id: "biz", name: "Buy a business", color: "#ff9d3c",
    needs: {"start": 75, "finish": 70, "calm": 70, "people": 55},
    debt: 0.9, risk: 0.85, upside: 0.9, desk: 0.4, known: 0.45, portability: 0.65, partner: 0.6,
    stages: ["Work in the trade", "Manager", "Owner"],
    experiment: {"activity": "Draw a week of costs and sales for an imaginary small business", "cost": "1 hour, free", "learn": "Whether the day-to-day trade-offs interest you"},
  },
  {
    id: "elec", name: "Electrician", color: "#a9d46a",
    needs: {"finish": 62, "think": 45, "calm": 45},
    debt: 0.02, risk: 0.2, upside: 0.5, desk: 0.05, known: 0.85, portability: 0.95,
    stages: ["Paid apprenticeship", "Licensed electrician", "Own crew"],
    experiment: {"activity": "Try an online circuit simulator and draw the circuit you made", "cost": "45 minutes, free", "learn": "Whether tracing and fixing a circuit holds your interest"},
  },
  {
    id: "city", name: "City planning", color: "#ff7a8a",
    needs: {"finish": 55, "people": 50, "think": 55},
    debt: 0.5, risk: 0.05, upside: 0.15, desk: 0.8, known: 0.7, portability: 0.55,
    stages: ["Planning degree", "City planner", "Department lead"],
    experiment: {"activity": "Watch part of a public city council recording and summarize two sides of one issue", "cost": "45 minutes, free", "learn": "Whether shared decisions about places interest you"},
  },
];

export const paths = pathCatalog.map(path => ({ ...path, wage: wageRecords[path.id] }));
